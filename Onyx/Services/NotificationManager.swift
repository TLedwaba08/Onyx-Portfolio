//
//  NotificationManager.swift
//  Onyx
//
//  Created on 2026/06/17.
//

import UserNotifications

final class NotificationManager {

    static let shared = NotificationManager()

    private let proactiveCheckInID = "onyx.proactive.checkin"

    func requestPermission() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func hasPermission() async -> Bool {
        let settings = await UNUserNotificationCenter.current()
            .notificationSettings()

        return settings.authorizationStatus == .authorized ||
               settings.authorizationStatus == .provisional
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current()
            .notificationSettings()

        return settings.authorizationStatus
    }

    // MARK: - Proactive check-in scheduling
    // FIXED, previously this used a floating hoursFromNow offset (26h
    // from whenever the app happened to background), meaning the actual
    // delivery time was effectively random relative to the user's real
    // daily rhythm — background at 3am, get pinged at 5am. Now schedules
    // for a fixed, sensible time of day instead, the same pattern the
    // streak reminder already used correctly. Also naturally helps with
    // frequency — since this always resolves to "the next sensible
    // check-in slot," backgrounding the app multiple times in one day
    // no longer creates a fresh floating countdown each time.
    private let checkInHour = 18 // 6pm local time — end-of-day, plausible pause point

    func scheduleProactiveCheckIn(
        message: String,
        onyxNickname: String
    ) async {
        guard await hasPermission() else { return }

        let calendar = Calendar.current
        let now = Date()

        // If it's already past the check-in hour today, schedule for
        // tomorrow instead — never schedule something in the past.
        var targetComponents = calendar.dateComponents([.year, .month, .day], from: now)
        targetComponents.hour = checkInHour
        targetComponents.minute = 0

        guard var targetDate = calendar.date(from: targetComponents) else { return }
        if targetDate <= now {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: targetDate) else { return }
            targetDate = nextDay
        }

        let content = UNMutableNotificationContent()
        content.title = onyxNickname
        content.body  = message
        content.sound = .default

        let triggerComponents = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: targetDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)

        let request = UNNotificationRequest(
            identifier: proactiveCheckInID,
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [proactiveCheckInID]
        )

        try? await UNUserNotificationCenter.current().add(request)
    }

    func cancelProactiveCheckIn() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [proactiveCheckInID]
        )
    }

    // MARK: - Streak reminder scheduling
    private let streakReminderID = "onyx.streak.reminder"

    func scheduleStreakReminder(message: String, onyxNickname: String) async {
        guard await hasPermission() else { return }

        let calendar = Calendar.current
        let now = Date()

        var targetComponents = calendar.dateComponents([.year, .month, .day], from: now)
        targetComponents.hour = 20
        targetComponents.minute = 0

        guard var targetDate = calendar.date(from: targetComponents) else { return }
        if targetDate <= now {
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: targetDate) else { return }
            targetDate = nextDay
        }

        let content = UNMutableNotificationContent()
        content.title = onyxNickname
        content.body  = message
        content.sound = .default

        let triggerComponents = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: targetDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)

        let request = UNNotificationRequest(
            identifier: streakReminderID,
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [streakReminderID]
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    func cancelStreakReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [streakReminderID]
        )
    }

    func isProactiveCheckIn(_ identifier: String) -> Bool {
        identifier == proactiveCheckInID
    }
}

// MARK: - Notification tap handling
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let identifier = response.notification.request.identifier
        if NotificationManager.shared.isProactiveCheckIn(identifier) {
            // Pass the notification's actual body text along, so
            // HomeView can generate a self-aware reaction to it rather
            // than just repeating the same text as the in-app message.
            NotificationCenter.default.post(
                name: .onyxNotificationTapped,
                object: response.notification.request.content.body
            )
        }
        completionHandler()
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

extension Notification.Name {
    static let onyxNotificationTapped = Notification.Name("onyxNotificationTapped")
}

/*
import UserNotifications

final class NotificationManager {

    static let shared = NotificationManager()

    // Identifier for the proactive check-in notification — used so we
    // can reliably cancel/replace it without touching any other
    // notification category the app might add later.
    private let proactiveCheckInID = "onyx.proactive.checkin"

    func requestPermission() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func hasPermission() async -> Bool {
        let settings = await UNUserNotificationCenter.current()
            .notificationSettings()

        return settings.authorizationStatus == .authorized ||
               settings.authorizationStatus == .provisional
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        let settings = await UNUserNotificationCenter.current()
            .notificationSettings()

        return settings.authorizationStatus
    }

    // MARK: - Proactive check-in scheduling

    /// Schedules a local notification styled like a real text message —
    /// Onyx's nickname as the sender, the message itself as the body.
    /// Fires `hoursFromNow` in the future. Replaces any previously
    /// scheduled check-in automatically (same identifier).
    func scheduleProactiveCheckIn(
        message: String,
        onyxNickname: String,
        hoursFromNow: Double = 26
    ) async {
        guard await hasPermission() else { return }

        let content = UNMutableNotificationContent()
        content.title = onyxNickname
        content.body  = message
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(
            timeInterval: hoursFromNow * 3600,
            repeats: false
        )

        let request = UNNotificationRequest(
            identifier: proactiveCheckInID,
            content: content,
            trigger: trigger
        )

        // Remove any existing one first — UNUserNotificationCenter would
        // otherwise just leave the old one pending alongside this one
        // since they'd technically be separate requests without this.
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [proactiveCheckInID]
        )

        try? await UNUserNotificationCenter.current().add(request)
    }

    /// Cancels the scheduled proactive check-in — called when the user
    /// reopens the app, since they're clearly not "away" anymore.
    func cancelProactiveCheckIn() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [proactiveCheckInID]
        )
    }

    // MARK: - Streak reminder scheduling
    // Entirely separate identifier from the proactive check-in above —
    // gated independently by settings.notifyStreak, so toggling one
    // never affects the other, and both can be active simultaneously
    // without conflict.
    private let streakReminderID = "onyx.streak.reminder"

    /// Schedules a one-time reminder for tomorrow evening, warning the
    /// user their streak is at risk if they haven't checked in by then.
    /// Re-called on every app open (see AuthViewModel/HomeView) so it's
    /// always freshly scheduled for "the next day the user might miss,"
    /// cancelling and replacing the previous one each time.
    func scheduleStreakReminder(message: String, onyxNickname: String) async {
        guard await hasPermission() else { return }

        var components = DateComponents()
        components.hour   = 20 // 8pm local time
        components.minute = 0

        guard
            let today = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month, .day], from: Date())),
            let tomorrowAtReminderTime = Calendar.current.date(
                byAdding: .day, value: 1,
                to: Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: today) ?? Date()
            )
        else { return }

        let content = UNMutableNotificationContent()
        content.title = onyxNickname
        content.body  = message
        content.sound = .default

        let triggerComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: tomorrowAtReminderTime
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)

        let request = UNNotificationRequest(
            identifier: streakReminderID,
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [streakReminderID]
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// Cancels the scheduled streak reminder — called whenever the user
    /// checks in, since today's risk is resolved (a fresh one gets
    /// scheduled for tomorrow right after this in the same flow).
    func cancelStreakReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [streakReminderID]
        )
    }

    /// Whether a given notification identifier is the proactive check-in
    /// — used by the app delegate to decide whether tapping it should
    /// navigate straight to ChatView.
    func isProactiveCheckIn(_ identifier: String) -> Bool {
        identifier == proactiveCheckInID
    }
}

// MARK: - Notification tap handling
/// Detects when the user taps the proactive check-in notification
/// specifically, and posts a notification the app can observe to
/// navigate straight to ChatView — since that's clearly what the user
/// wants to see, not the home screen first.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let identifier = response.notification.request.identifier
        if NotificationManager.shared.isProactiveCheckIn(identifier) {
            NotificationCenter.default.post(name: .onyxNotificationTapped, object: nil)
        }
        completionHandler()
    }

    // Show the notification banner even while the app is in the
    // foreground — otherwise a check-in that fires while the app happens
    // to be open would be silently swallowed.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

extension Notification.Name {
    static let onyxNotificationTapped = Notification.Name("onyxNotificationTapped")
}
*/
