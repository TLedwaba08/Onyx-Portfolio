//
//  ProactiveMessageService.swift
//  Onyx
//
//  Created on 2026/07/04.
//

import Foundation
import FirebaseFirestore

@MainActor
final class ProactiveMessageService {

    private let db = Firestore.firestore()
    private let apiService = APIService()
    private let memoriesService = MemoriesService()

    private let notableFreshnessWindow: TimeInterval = 3 * 24 * 3600

    private func fetchUser(uid: String) async -> User? {
        try? await db.collection("users").document(uid).getDocument(as: User.self)
    }

    // MARK: - Called when the app enters background
    // FIXED: previously scheduled a check-in unconditionally every
    // single time the app backgrounded, with no check for whether the
    // user had already talked to Onyx that day — causing the reported
    // "sends even after I already spoke to him today" bug. Now skips
    // entirely (and cancels anything already scheduled from earlier in
    // the day) once dailyMessageDate confirms today already has a
    // genuine conversation.
    func handleAppBackgrounded(uid: String) async {
        guard let user = await fetchUser(uid: uid) else { return }

        let today = StreakService.todayString()
        if user.dailyMessageDate == today {
            // Already talked today — no check-in needed, and cancel
            // anything scheduled earlier today before this conversation
            // happened.
            NotificationManager.shared.cancelProactiveCheckIn()
            return
        }

        // FIXED — previously this only checked dailyMessageDate (has
        // the USER sent a message today), with no separate memory of
        // "have I already sent a check-in today" independent of a
        // reply. That meant every background→foreground cycle without
        // an actual reply in between scheduled and delivered ANOTHER
        // check-in message — repeating indefinitely, once per cycle,
        // until the user finally responded. Same fix pattern as the
        // greeting: a persisted date, checked before scheduling again.
        if user.lastProactiveMessageSentDate == today {
            return
        }

        let message = await buildMessage(for: user, uid: uid)

        try? await db.collection("users").document(uid).updateData([
            "pending_proactive_message": message,
            "pending_proactive_set_at":  Timestamp(date: Date()),
            "last_proactive_message_sent_date": today,
        ])

        if let notableText = user.lastNotableText,
           !user.lastNotableUsed,
           message.localizedCaseInsensitiveContains(extractKeyword(from: notableText)) {
            try? await db.collection("users").document(uid).updateData([
                "last_notable_used": true
            ])
        }

        await NotificationManager.shared.scheduleProactiveCheckIn(
            message: message,
            onyxNickname: user.onyxNickname
        )
    }

    // MARK: - Called when the app becomes active
    // FIXED: previously required 20 hours to have elapsed since the
    // message was set before showing it — a second, independent gate
    // that could easily disagree with the notification's own fixed
    // 6pm schedule (e.g. backgrounding at 2pm meant only ~4 hours had
    // passed by 6pm, well under the old threshold, so tapping the
    // notification showed nothing). Since scheduling now only happens
    // when it's genuinely appropriate (see handleAppBackgrounded
    // above), showing the pending message on open is now unconditional
    // — no second, conflicting gate on top.
    func handleAppForegrounded(uid: String) async -> String? {
        NotificationManager.shared.cancelProactiveCheckIn()

        // FIXED — previously read the pending message, then separately
        // deleted it in a second step. If two checks happened close
        // together for any reason (even just a fraction of a second
        // apart, not necessarily perfectly simultaneous — a brief
        // system-level interruption, an accidental double-trigger,
        // anything), both could read the message before either one's
        // delete completed, and both would inject it — a genuine
        // duplicate, regardless of what caused the double-call in the
        // first place. A Firestore transaction makes the read-and-claim
        // a single atomic step: only one caller can ever actually walk
        // away with the message, no matter how many run close together.
        let docRef = db.collection("users").document(uid)

        let claimedMessage: String? = try? await db.runTransaction { transaction, errorPointer in
            let snapshot: DocumentSnapshot
            do {
                snapshot = try transaction.getDocument(docRef)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }

            guard let pendingMessage = snapshot.get("pending_proactive_message") as? String else {
                return nil
            }

            transaction.updateData([
                "pending_proactive_message": FieldValue.delete(),
                "pending_proactive_set_at":  FieldValue.delete(),
            ], forDocument: docRef)

            return pendingMessage
        } as? String

        #if DEBUG
        if claimedMessage == nil {
            print("🧪 handleAppForegrounded: no pending message found (transaction)")
        }
        #endif

        return claimedMessage
    }

    // MARK: - Notification-tap-aware reaction
    func handleNotificationTapReaction(originalText: String, uid: String) async -> String {
        guard let user = await fetchUser(uid: uid) else { return originalText }
        let memories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }

        if let generated = try? await apiService.generateNotificationTapReaction(
            originalNotificationText: originalText,
            userName: user.yourName,
            streakCount: user.streakCount,
            activeMemories: memories
        ), !generated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return generated.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return originalText
    }

    // MARK: - New-day greeting eligibility
    /// A fresh Firestore check, done once at the exact moment it's
    /// needed — deliberately NOT a cached/pre-computed flag managed
    /// separately in HomeView, since that architecture had a real race:
    /// onAppear's synchronous flag-setting isn't guaranteed to run
    /// before scenePhase first becomes .active on cold launch, and two
    /// overlapping .active transitions could both see a stale "true"
    /// before either cleared it. A single fresh check right when it's
    /// used has no such window.
    ///
    /// FIXED — previously checked ONLY dailyMessageDate (has the USER
    /// sent a message today), which never accounts for Onyx having
    /// already greeted first. Injecting a greeting doesn't touch
    /// dailyMessageDate at all, since that field only reflects the
    /// user's OWN activity — so if the user saw the greeting but didn't
    /// reply, the very next open still read "hasn't messaged today"
    /// and fired again. Now also requires lastGreetingDate != today,
    /// a separate signal set the moment a greeting is actually sent,
    /// independent of whether the user ever responds to it.
    func shouldShowNewDayGreeting(uid: String) async -> Bool {
        guard let user = await fetchUser(uid: uid) else { return false }
        let today = StreakService.todayString()
        let userHasntMessaged = user.dailyMessageDate != today
        let notAlreadyGreetedToday = user.lastGreetingDate != today
        return userHasntMessaged && notAlreadyGreetedToday
    }

    /// Records that a greeting was actually sent today — called
    /// immediately when a greeting is generated, BEFORE it's injected
    /// into the chat, so even if two overlapping checks somehow both
    /// pass the eligibility check before either finishes, this write
    /// happening as early as possible minimizes that window.
    func recordGreetingSentToday(uid: String) async {
        let today = StreakService.todayString()
        try? await db.collection("users").document(uid).updateData([
            "last_greeting_date": today
        ])
    }

    // MARK: - Streak reminder eligibility
    /// A fresh Firestore check for whether a real conversation already
    /// happened today — used to gate the evening streak reminder.
    /// Deliberately NOT read from AuthViewModel's cached currentUser,
    /// since dailyMessageDate is written directly by ConversationService
    /// without ever updating that local cache — a stale read could
    /// incorrectly schedule (or skip) the reminder based on outdated
    /// information from earlier in the same session.
    func hasMessagedToday(uid: String) async -> Bool {
        guard let user = await fetchUser(uid: uid) else { return false }
        let today = StreakService.todayString()
        return user.dailyMessageDate == today
    }

    // MARK: - New-day greeting
    func generateNewDayGreeting(uid: String) async -> String? {
        guard let user = await fetchUser(uid: uid) else { return nil }
        let memories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }

        return try? await apiService.generateNewDayGreeting(
            userName: user.yourName,
            streakCount: user.streakCount,
            activeMemories: memories
        )
    }

    // MARK: - Content decision
    private func buildMessage(for user: User, uid: String) async -> String {
        let memories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }

        let hasFreshNotable: Bool = {
            guard
                let notableAt = user.lastNotableAt?.dateValue(),
                !user.lastNotableUsed
            else { return false }
            return Date().timeIntervalSince(notableAt) < notableFreshnessWindow
        }()

        guard hasFreshNotable || !memories.isEmpty else {
            return OnyxProactiveLines.random()
        }

        let notableText = hasFreshNotable ? (user.lastNotableText ?? "") : ""

        if let generated = try? await apiService.generateProactiveCallback(
            referencing: notableText,
            userName: user.yourName,
            streakCount: user.streakCount,
            activeMemories: memories
        ), !generated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return generated.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return OnyxProactiveLines.random()
    }

    private func extractKeyword(from text: String) -> String {
        let words = text.split(separator: " ").filter { $0.count > 4 }
        if let first = words.first {
            return String(first)
        }
        return text
    }

    // MARK: - Debug testing
    // NOTE: with the 20-hour elapsed gate removed from
    // handleAppForegrounded, "Simulate 2h inactivity (should NOT
    // trigger)" in SettingsView no longer reflects real behavior — any
    // pending message now shows regardless of elapsed time, since that
    // gate was specifically what this test button was demonstrating.
    // Worth removing or relabeling that specific debug button, since
    // it now tests something that's no longer how the system works.
    #if DEBUG
    func debugSimulateBackgroundedHoursAgo(_ hours: Double, uid: String) async {
        guard let user = await fetchUser(uid: uid) else { return }
        let message = await buildMessage(for: user, uid: uid)
        let backdatedTime = Date().addingTimeInterval(-hours * 3600)

        try? await db.collection("users").document(uid).updateData([
            "pending_proactive_message": message,
            "pending_proactive_set_at":  Timestamp(date: backdatedTime),
        ])
        print("🧪 Debug: simulated background \(hours)h ago")
    }
    #endif
}

/*
import Foundation
import FirebaseFirestore

@MainActor
final class ProactiveMessageService {

    private let db = Firestore.firestore()
    private let apiService = APIService()
    private let memoriesService = MemoriesService()

    private let notableFreshnessWindow: TimeInterval = 3 * 24 * 3600

    private func fetchUser(uid: String) async -> User? {
        try? await db.collection("users").document(uid).getDocument(as: User.self)
    }

    // MARK: - Called when the app enters background
    // FIXED: previously scheduled a check-in unconditionally every
    // single time the app backgrounded, with no check for whether the
    // user had already talked to Onyx that day — causing the reported
    // "sends even after I already spoke to him today" bug. Now skips
    // entirely (and cancels anything already scheduled from earlier in
    // the day) once dailyMessageDate confirms today already has a
    // genuine conversation.
    func handleAppBackgrounded(uid: String) async {
        guard let user = await fetchUser(uid: uid) else { return }

        let today = StreakService.todayString()
        if user.dailyMessageDate == today {
            // Already talked today — no check-in needed, and cancel
            // anything scheduled earlier today before this conversation
            // happened.
            NotificationManager.shared.cancelProactiveCheckIn()
            return
        }

        let message = await buildMessage(for: user, uid: uid)

        try? await db.collection("users").document(uid).updateData([
            "pending_proactive_message": message,
            "pending_proactive_set_at":  Timestamp(date: Date()),
        ])

        if let notableText = user.lastNotableText,
           !user.lastNotableUsed,
           message.localizedCaseInsensitiveContains(extractKeyword(from: notableText)) {
            try? await db.collection("users").document(uid).updateData([
                "last_notable_used": true
            ])
        }

        await NotificationManager.shared.scheduleProactiveCheckIn(
            message: message,
            onyxNickname: user.onyxNickname
        )
    }

    // MARK: - Called when the app becomes active
    // FIXED: previously required 20 hours to have elapsed since the
    // message was set before showing it — a second, independent gate
    // that could easily disagree with the notification's own fixed
    // 6pm schedule (e.g. backgrounding at 2pm meant only ~4 hours had
    // passed by 6pm, well under the old threshold, so tapping the
    // notification showed nothing). Since scheduling now only happens
    // when it's genuinely appropriate (see handleAppBackgrounded
    // above), showing the pending message on open is now unconditional
    // — no second, conflicting gate on top.
    func handleAppForegrounded(uid: String) async -> String? {
        NotificationManager.shared.cancelProactiveCheckIn()

        guard let user = await fetchUser(uid: uid) else { return nil }

        guard let pendingMessage = user.pendingProactiveMessage else {
            #if DEBUG
            print("🧪 handleAppForegrounded: no pending message found on fresh fetch")
            #endif
            return nil
        }

        try? await db.collection("users").document(uid).updateData([
            "pending_proactive_message": FieldValue.delete(),
            "pending_proactive_set_at":  FieldValue.delete(),
        ])

        return pendingMessage
    }

    // MARK: - Notification-tap-aware reaction
    func handleNotificationTapReaction(originalText: String, uid: String) async -> String {
        guard let user = await fetchUser(uid: uid) else { return originalText }
        let memories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }

        if let generated = try? await apiService.generateNotificationTapReaction(
            originalNotificationText: originalText,
            userName: user.yourName,
            streakCount: user.streakCount,
            activeMemories: memories
        ), !generated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return generated.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return originalText
    }

    // MARK: - New-day greeting eligibility
    /// A fresh Firestore check, done once at the exact moment it's
    /// needed — deliberately NOT a cached/pre-computed flag managed
    /// separately in HomeView, since that architecture had a real race:
    /// onAppear's synchronous flag-setting isn't guaranteed to run
    /// before scenePhase first becomes .active on cold launch, and two
    /// overlapping .active transitions could both see a stale "true"
    /// before either cleared it. A single fresh check right when it's
    /// used has no such window.
    ///
    /// FIXED — previously checked ONLY dailyMessageDate (has the USER
    /// sent a message today), which never accounts for Onyx having
    /// already greeted first. Injecting a greeting doesn't touch
    /// dailyMessageDate at all, since that field only reflects the
    /// user's OWN activity — so if the user saw the greeting but didn't
    /// reply, the very next open still read "hasn't messaged today"
    /// and fired again. Now also requires lastGreetingDate != today,
    /// a separate signal set the moment a greeting is actually sent,
    /// independent of whether the user ever responds to it.
    func shouldShowNewDayGreeting(uid: String) async -> Bool {
        guard let user = await fetchUser(uid: uid) else { return false }
        let today = StreakService.todayString()
        let userHasntMessaged = user.dailyMessageDate != today
        let notAlreadyGreetedToday = user.lastGreetingDate != today
        return userHasntMessaged && notAlreadyGreetedToday
    }

    /// Records that a greeting was actually sent today — called
    /// immediately when a greeting is generated, BEFORE it's injected
    /// into the chat, so even if two overlapping checks somehow both
    /// pass the eligibility check before either finishes, this write
    /// happening as early as possible minimizes that window.
    func recordGreetingSentToday(uid: String) async {
        let today = StreakService.todayString()
        try? await db.collection("users").document(uid).updateData([
            "last_greeting_date": today
        ])
    }

    // MARK: - Streak reminder eligibility
    /// A fresh Firestore check for whether a real conversation already
    /// happened today — used to gate the evening streak reminder.
    /// Deliberately NOT read from AuthViewModel's cached currentUser,
    /// since dailyMessageDate is written directly by ConversationService
    /// without ever updating that local cache — a stale read could
    /// incorrectly schedule (or skip) the reminder based on outdated
    /// information from earlier in the same session.
    func hasMessagedToday(uid: String) async -> Bool {
        guard let user = await fetchUser(uid: uid) else { return false }
        let today = StreakService.todayString()
        return user.dailyMessageDate == today
    }

    // MARK: - New-day greeting
    func generateNewDayGreeting(uid: String) async -> String? {
        guard let user = await fetchUser(uid: uid) else { return nil }
        let memories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }

        return try? await apiService.generateNewDayGreeting(
            userName: user.yourName,
            streakCount: user.streakCount,
            activeMemories: memories
        )
    }

    // MARK: - Content decision
    private func buildMessage(for user: User, uid: String) async -> String {
        let memories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }

        let hasFreshNotable: Bool = {
            guard
                let notableAt = user.lastNotableAt?.dateValue(),
                !user.lastNotableUsed
            else { return false }
            return Date().timeIntervalSince(notableAt) < notableFreshnessWindow
        }()

        guard hasFreshNotable || !memories.isEmpty else {
            return OnyxProactiveLines.random()
        }

        let notableText = hasFreshNotable ? (user.lastNotableText ?? "") : ""

        if let generated = try? await apiService.generateProactiveCallback(
            referencing: notableText,
            userName: user.yourName,
            streakCount: user.streakCount,
            activeMemories: memories
        ), !generated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return generated.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return OnyxProactiveLines.random()
    }

    private func extractKeyword(from text: String) -> String {
        let words = text.split(separator: " ").filter { $0.count > 4 }
        if let first = words.first {
            return String(first)
        }
        return text
    }

    // MARK: - Debug testing
    // NOTE: with the 20-hour elapsed gate removed from
    // handleAppForegrounded, "Simulate 2h inactivity (should NOT
    // trigger)" in SettingsView no longer reflects real behavior — any
    // pending message now shows regardless of elapsed time, since that
    // gate was specifically what this test button was demonstrating.
    // Worth removing or relabeling that specific debug button, since
    // it now tests something that's no longer how the system works.
    #if DEBUG
    func debugSimulateBackgroundedHoursAgo(_ hours: Double, uid: String) async {
        guard let user = await fetchUser(uid: uid) else { return }
        let message = await buildMessage(for: user, uid: uid)
        let backdatedTime = Date().addingTimeInterval(-hours * 3600)

        try? await db.collection("users").document(uid).updateData([
            "pending_proactive_message": message,
            "pending_proactive_set_at":  Timestamp(date: backdatedTime),
        ])
        print("🧪 Debug: simulated background \(hours)h ago")
    }
    #endif
}
*/
