//
//  ConversationService.swift
//  Onyx
//
//  Created on 2026/07/01.
//

import Foundation
import FirebaseFirestore

final class ConversationService {

    private let db = Firestore.firestore()

    // Firestore path: users/{uid}/messages/{messageId}
    private func messagesRef(for uid: String) -> CollectionReference {
        db.collection("users").document(uid).collection("messages")
    }

    // MARK: - Load history
    /// Loads the most recent `limit` messages for the user, ordered oldest first
    /// so they display correctly in ChatView. Called once on ChatViewModel init.
    func loadHistory(uid: String, limit: Int = 60) async throws -> [ChatMessage] {
        let snapshot = try await messagesRef(for: uid)
            .order(by: "created_at", descending: true)
            .limit(to: limit)
            .getDocuments()

        let messages = try snapshot.documents.compactMap { doc in
            try doc.data(as: ChatMessage.self)
        }

        // Reverse so oldest message is first (Firestore returns newest first)
        return messages.reversed()
    }

    // MARK: - Save message
    /// Saves a single message to Firestore. Called after every user message
    /// and every Onyx reply so history builds up in real time.
    /// Uses the message's own ID as the document ID for idempotency.
    func save(message: ChatMessage, uid: String) async throws {
        try messagesRef(for: uid)
            .document(message.id)
            .setData(from: message)
    }

    // MARK: - Save pair
    /// Convenience method to save a user message and Onyx's reply together.
    /// Both writes happen concurrently — no need to wait for one before the other.
    func savePair(userMessage: ChatMessage, onyxReply: ChatMessage, uid: String) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await self.save(message: userMessage, uid: uid) }
            group.addTask { try? await self.save(message: onyxReply,   uid: uid) }
        }
    }

    // MARK: - Pin / unpin
    /// Persists pin state for a single message. Cap enforcement (max
    /// pinned count, banner on limit) happens in ChatViewModel before
    /// this is ever called — this method just writes whatever decision
    /// was already made.
    func setPinned(_ isPinned: Bool, messageId: String, uid: String) async {
        try? await messagesRef(for: uid).document(messageId).updateData([
            "is_pinned": isPinned
        ])
    }

    // MARK: - Delete single message
    /// For the long-press-to-delete bubble interaction — removes just
    /// one message, not the whole history. Lower stakes than the full
    /// wipe (single item, easily bounded), so unlike clearAllMessages
    /// this doesn't need its own confirmation dialog — matches standard
    /// messaging-app convention (iMessage, WhatsApp) where deleting one
    /// message is a direct action, not a guarded one.
    func deleteMessage(messageId: String, uid: String) async {
        try? await messagesRef(for: uid).document(messageId).delete()
    }

    // MARK: - Delete all messages
    /// Full permanent wipe of the entire message history, used by the
    /// "clear chat and memory" action. Firestore batches cap at 500
    /// operations, so a genuinely large history (months of testing, in
    /// this app's own case) is deleted across multiple batches rather
    /// than assuming everything fits in one.
    func deleteAllMessages(uid: String) async {
        guard let snapshot = try? await messagesRef(for: uid).getDocuments() else { return }
        let documents = snapshot.documents
        guard !documents.isEmpty else { return }

        for chunkStart in stride(from: 0, to: documents.count, by: 500) {
            let chunk = documents[chunkStart..<min(chunkStart + 500, documents.count)]
            let batch = db.batch()
            for doc in chunk {
                batch.deleteDocument(doc.reference)
            }
            try? await batch.commit()
        }
    }

    // MARK: - Notable moment tracking
    /// Records the most recent emotionally-significant exchange on the
    /// user document, so a later proactive check-in can reference it
    /// specifically instead of pulling a generic pre-written line.
    func recordNotableMoment(_ text: String, uid: String) async {
        let monthKey = currentMonthKey
        try? await db.collection("users").document(uid).updateData([
            "last_notable_text": text,
            "last_notable_at":   Timestamp(date: Date()),
            "last_notable_used": false,
            "monthly_stats.\(monthKey).notable_count": FieldValue.increment(Int64(1)),
        ])
    }

    // MARK: - Streak detail tracking
    private var currentMonthKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    /// Records today as an active day (safe to call repeatedly — arrayUnion
    /// never creates duplicates) and increments this month's message count.
    /// Called once per sent message, text or voice.
    func recordMessageSent(uid: String) async {
        let today = StreakService.todayString()
        let monthKey = currentMonthKey

        try? await db.collection("users").document(uid).updateData([
            "active_days": FieldValue.arrayUnion([today]),
            "monthly_stats.\(monthKey).messages": FieldValue.increment(Int64(1)),
        ])
    }

    /// Adds elapsed foreground seconds to this month's screen time total.
    /// Called from HomeView when the app backgrounds, passing how long
    /// it had been in the foreground since it last became active.
    func recordScreenTime(seconds: Int, uid: String) async {
        guard seconds > 0 else { return }
        let monthKey = currentMonthKey

        try? await db.collection("users").document(uid).updateData([
            "monthly_stats.\(monthKey).screen_time_seconds": FieldValue.increment(Int64(seconds)),
        ])
    }

    // MARK: - Daily message cap (paywall gating)
    /// Checks whether the free-tier daily message cap has been reached,
    /// and if not, increments the count. Unlike the atomic increments
    /// above, this needs a read-then-write since it must detect a day
    /// change and reset the count rather than just adding to it forever.
    ///
    /// Returns the count AFTER this check (including the increment if
    /// one happened) and whether the message is allowed to proceed.
    /// Call this BEFORE sending a message — if `isAllowed` is false,
    /// don't call the API, don't append the message, present the
    /// paywall instead.
    /// Records today's date as the last day a message was sent —
    /// WITHOUT any cap-checking. For genuinely paying subscribers,
    /// canSendMessage() skips checkAndIncrementDailyMessageCount
    /// entirely (correctly, since caps don't apply to them), but that
    /// was also the ONLY place dailyMessageDate ever got written —
    /// meaning subscribers never had this field update at all, which
    /// broke every OTHER system depending on it (the new-day greeting,
    /// the streak reminder). This exists specifically to keep that
    /// field accurate for everyone, regardless of subscription status,
    /// decoupled from cap enforcement.
    func recordDailyMessageDateOnly(uid: String) async {
        let today = StreakService.todayString()
        try? await db.collection("users").document(uid).updateData([
            "daily_message_date": today
        ])
    }

    func checkAndIncrementDailyMessageCount(
        uid: String,
        dailyCap: Int
    ) async -> (count: Int, isAllowed: Bool) {
        let today = StreakService.todayString()
        let docRef = db.collection("users").document(uid)

        do {
            let snapshot = try await docRef.getDocument()
            let currentDate  = snapshot.get("daily_message_date") as? String
            let currentCount = snapshot.get("daily_message_count") as? Int ?? 0

            // Different day (or first ever message) — reset to 1 and allow.
            guard currentDate == today else {
                try await docRef.updateData([
                    "daily_message_count": 1,
                    "daily_message_date":  today,
                ])
                return (1, true)
            }

            // Same day — check against the cap before incrementing.
            guard currentCount < dailyCap else {
                return (currentCount, false)
            }

            let newCount = currentCount + 1
            try await docRef.updateData([
                "daily_message_count": newCount,
                "daily_message_date":  today,
            ])
            return (newCount, true)

        } catch {
            #if DEBUG
            print("⚠️ checkAndIncrementDailyMessageCount error")
            #endif
            return (0, true)
        }
    }

    // MARK: - Device-level daily cap (anti-account-hopping)
    /// A SECOND daily cap, tracked per physical device rather than per
    /// account — stored in its own top-level collection, not tied to
    /// any Firebase uid. This closes the gap where someone creates a
    /// fresh throwaway account (free, instant) purely to reset their
    /// per-account message allowance. The device ID comes from Keychain,
    /// which survives app deletion/reinstall, so a new account on the
    /// SAME device doesn't get a fresh device-level allowance.
    ///
    /// Same read-then-write day-reset logic as the per-account version
    /// above, just keyed by deviceID in a separate collection.
    func checkAndIncrementDeviceMessageCount(
        deviceID: String,
        dailyCap: Int
    ) async -> (count: Int, isAllowed: Bool) {
        let today = StreakService.todayString()
        let docRef = db.collection("device_limits").document(deviceID)

        do {
            let snapshot = try await docRef.getDocument()
            let currentDate  = snapshot.get("daily_message_date") as? String
            let currentCount = snapshot.get("daily_message_count") as? Int ?? 0

            guard currentDate == today else {
                try await docRef.setData([
                    "daily_message_count": 1,
                    "daily_message_date":  today,
                ], merge: true)
                return (1, true)
            }

            guard currentCount < dailyCap else {
                return (currentCount, false)
            }

            let newCount = currentCount + 1
            try await docRef.setData([
                "daily_message_count": newCount,
                "daily_message_date":  today,
            ], merge: true)
            return (newCount, true)

        } catch {
            #if DEBUG
            print("⚠️ checkAndIncrementDeviceMessageCount error")
            #endif
            return (0, true)
        }
    }
}

/*
import Foundation
import FirebaseFirestore

final class ConversationService {

    private let db = Firestore.firestore()

    // Firestore path: users/{uid}/messages/{messageId}
    private func messagesRef(for uid: String) -> CollectionReference {
        db.collection("users").document(uid).collection("messages")
    }

    // MARK: - Load history
    /// Loads the most recent `limit` messages for the user, ordered oldest first
    /// so they display correctly in ChatView. Called once on ChatViewModel init.
    func loadHistory(uid: String, limit: Int = 60) async throws -> [ChatMessage] {
        let snapshot = try await messagesRef(for: uid)
            .order(by: "created_at", descending: true)
            .limit(to: limit)
            .getDocuments()

        let messages = try snapshot.documents.compactMap { doc in
            try doc.data(as: ChatMessage.self)
        }

        // Reverse so oldest message is first (Firestore returns newest first)
        return messages.reversed()
    }

    // MARK: - Save message
    /// Saves a single message to Firestore. Called after every user message
    /// and every Onyx reply so history builds up in real time.
    /// Uses the message's own ID as the document ID for idempotency.
    func save(message: ChatMessage, uid: String) async throws {
        try messagesRef(for: uid)
            .document(message.id)
            .setData(from: message)
    }

    // MARK: - Save pair
    /// Convenience method to save a user message and Onyx's reply together.
    /// Both writes happen concurrently — no need to wait for one before the other.
    func savePair(userMessage: ChatMessage, onyxReply: ChatMessage, uid: String) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await self.save(message: userMessage, uid: uid) }
            group.addTask { try? await self.save(message: onyxReply,   uid: uid) }
        }
    }

    // MARK: - Pin / unpin
    /// Persists pin state for a single message. Cap enforcement (max
    /// pinned count, banner on limit) happens in ChatViewModel before
    /// this is ever called — this method just writes whatever decision
    /// was already made.
    func setPinned(_ isPinned: Bool, messageId: String, uid: String) async {
        try? await messagesRef(for: uid).document(messageId).updateData([
            "is_pinned": isPinned
        ])
    }

    // MARK: - Delete single message
    /// For the long-press-to-delete bubble interaction — removes just
    /// one message, not the whole history. Lower stakes than the full
    /// wipe (single item, easily bounded), so unlike clearAllMessages
    /// this doesn't need its own confirmation dialog — matches standard
    /// messaging-app convention (iMessage, WhatsApp) where deleting one
    /// message is a direct action, not a guarded one.
    func deleteMessage(messageId: String, uid: String) async {
        try? await messagesRef(for: uid).document(messageId).delete()
    }

    // MARK: - Delete all messages
    /// Full permanent wipe of the entire message history, used by the
    /// "clear chat and memory" action. Firestore batches cap at 500
    /// operations, so a genuinely large history (months of testing, in
    /// this app's own case) is deleted across multiple batches rather
    /// than assuming everything fits in one.
    func deleteAllMessages(uid: String) async {
        guard let snapshot = try? await messagesRef(for: uid).getDocuments() else { return }
        let documents = snapshot.documents
        guard !documents.isEmpty else { return }

        for chunkStart in stride(from: 0, to: documents.count, by: 500) {
            let chunk = documents[chunkStart..<min(chunkStart + 500, documents.count)]
            let batch = db.batch()
            for doc in chunk {
                batch.deleteDocument(doc.reference)
            }
            try? await batch.commit()
        }
    }

    // MARK: - Notable moment tracking
    /// Records the most recent emotionally-significant exchange on the
    /// user document, so a later proactive check-in can reference it
    /// specifically instead of pulling a generic pre-written line.
    func recordNotableMoment(_ text: String, uid: String) async {
        let monthKey = currentMonthKey
        try? await db.collection("users").document(uid).updateData([
            "last_notable_text": text,
            "last_notable_at":   Timestamp(date: Date()),
            "last_notable_used": false,
            "monthly_stats.\(monthKey).notable_count": FieldValue.increment(Int64(1)),
        ])
    }

    // MARK: - Streak detail tracking
    private var currentMonthKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    /// Records today as an active day (safe to call repeatedly — arrayUnion
    /// never creates duplicates) and increments this month's message count.
    /// Called once per sent message, text or voice.
    func recordMessageSent(uid: String) async {
        let today = StreakService.todayString()
        let monthKey = currentMonthKey

        try? await db.collection("users").document(uid).updateData([
            "active_days": FieldValue.arrayUnion([today]),
            "monthly_stats.\(monthKey).messages": FieldValue.increment(Int64(1)),
        ])
    }

    /// Adds elapsed foreground seconds to this month's screen time total.
    /// Called from HomeView when the app backgrounds, passing how long
    /// it had been in the foreground since it last became active.
    func recordScreenTime(seconds: Int, uid: String) async {
        guard seconds > 0 else { return }
        let monthKey = currentMonthKey

        try? await db.collection("users").document(uid).updateData([
            "monthly_stats.\(monthKey).screen_time_seconds": FieldValue.increment(Int64(seconds)),
        ])
    }

    // MARK: - Daily message cap (paywall gating)
    /// Checks whether the free-tier daily message cap has been reached,
    /// and if not, increments the count. Unlike the atomic increments
    /// above, this needs a read-then-write since it must detect a day
    /// change and reset the count rather than just adding to it forever.
    ///
    /// Returns the count AFTER this check (including the increment if
    /// one happened) and whether the message is allowed to proceed.
    /// Call this BEFORE sending a message — if `isAllowed` is false,
    /// don't call the API, don't append the message, present the
    /// paywall instead.
    func checkAndIncrementDailyMessageCount(
        uid: String,
        dailyCap: Int
    ) async -> (count: Int, isAllowed: Bool) {
        let today = StreakService.todayString()
        let docRef = db.collection("users").document(uid)

        do {
            let snapshot = try await docRef.getDocument()
            let currentDate  = snapshot.get("daily_message_date") as? String
            let currentCount = snapshot.get("daily_message_count") as? Int ?? 0

            // Different day (or first ever message) — reset to 1 and allow.
            guard currentDate == today else {
                try await docRef.updateData([
                    "daily_message_count": 1,
                    "daily_message_date":  today,
                ])
                return (1, true)
            }

            // Same day — check against the cap before incrementing.
            guard currentCount < dailyCap else {
                return (currentCount, false)
            }

            let newCount = currentCount + 1
            try await docRef.updateData([
                "daily_message_count": newCount,
                "daily_message_date":  today,
            ])
            return (newCount, true)

        } catch {
            #if DEBUG
            print("⚠️ checkAndIncrementDailyMessageCount error")
            #endif
            return (0, true)
        }
    }

    // MARK: - Device-level daily cap (anti-account-hopping)
    /// A SECOND daily cap, tracked per physical device rather than per
    /// account — stored in its own top-level collection, not tied to
    /// any Firebase uid. This closes the gap where someone creates a
    /// fresh throwaway account (free, instant) purely to reset their
    /// per-account message allowance. The device ID comes from Keychain,
    /// which survives app deletion/reinstall, so a new account on the
    /// SAME device doesn't get a fresh device-level allowance.
    ///
    /// Same read-then-write day-reset logic as the per-account version
    /// above, just keyed by deviceID in a separate collection.
    func checkAndIncrementDeviceMessageCount(
        deviceID: String,
        dailyCap: Int
    ) async -> (count: Int, isAllowed: Bool) {
        let today = StreakService.todayString()
        let docRef = db.collection("device_limits").document(deviceID)

        do {
            let snapshot = try await docRef.getDocument()
            let currentDate  = snapshot.get("daily_message_date") as? String
            let currentCount = snapshot.get("daily_message_count") as? Int ?? 0

            guard currentDate == today else {
                try await docRef.setData([
                    "daily_message_count": 1,
                    "daily_message_date":  today,
                ], merge: true)
                return (1, true)
            }

            guard currentCount < dailyCap else {
                return (currentCount, false)
            }

            let newCount = currentCount + 1
            try await docRef.setData([
                "daily_message_count": newCount,
                "daily_message_date":  today,
            ], merge: true)
            return (newCount, true)

        } catch {
            #if DEBUG
            print("⚠️ checkAndIncrementDeviceMessageCount error")
            #endif
            return (0, true)
        }
    }
}
*/

/*
import Foundation
import FirebaseFirestore

final class ConversationService {

    private let db = Firestore.firestore()

    // Firestore path: users/{uid}/messages/{messageId}
    private func messagesRef(for uid: String) -> CollectionReference {
        db.collection("users").document(uid).collection("messages")
    }

    // MARK: - Load history
    /// Loads the most recent `limit` messages for the user, ordered oldest first
    /// so they display correctly in ChatView. Called once on ChatViewModel init.
    func loadHistory(uid: String, limit: Int = 60) async throws -> [ChatMessage] {
        let snapshot = try await messagesRef(for: uid)
            .order(by: "created_at", descending: true)
            .limit(to: limit)
            .getDocuments()

        let messages = try snapshot.documents.compactMap { doc in
            try doc.data(as: ChatMessage.self)
        }

        // Reverse so oldest message is first (Firestore returns newest first)
        return messages.reversed()
    }

    // MARK: - Save message
    /// Saves a single message to Firestore. Called after every user message
    /// and every Onyx reply so history builds up in real time.
    /// Uses the message's own ID as the document ID for idempotency.
    func save(message: ChatMessage, uid: String) async throws {
        try messagesRef(for: uid)
            .document(message.id)
            .setData(from: message)
    }

    // MARK: - Save pair
    /// Convenience method to save a user message and Onyx's reply together.
    /// Both writes happen concurrently — no need to wait for one before the other.
    func savePair(userMessage: ChatMessage, onyxReply: ChatMessage, uid: String) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { try? await self.save(message: userMessage, uid: uid) }
            group.addTask { try? await self.save(message: onyxReply,   uid: uid) }
        }
    }

    // MARK: - Delete single message
    /// For the long-press-to-delete bubble interaction — removes just
    /// one message, not the whole history. Lower stakes than the full
    /// wipe (single item, easily bounded), so unlike clearAllMessages
    /// this doesn't need its own confirmation dialog — matches standard
    /// messaging-app convention (iMessage, WhatsApp) where deleting one
    /// message is a direct action, not a guarded one.
    func deleteMessage(messageId: String, uid: String) async {
        try? await messagesRef(for: uid).document(messageId).delete()
    }

    // MARK: - Delete all messages
    /// Full permanent wipe of the entire message history, used by the
    /// "clear chat and memory" action. Firestore batches cap at 500
    /// operations, so a genuinely large history (months of testing, in
    /// this app's own case) is deleted across multiple batches rather
    /// than assuming everything fits in one.
    func deleteAllMessages(uid: String) async {
        guard let snapshot = try? await messagesRef(for: uid).getDocuments() else { return }
        let documents = snapshot.documents
        guard !documents.isEmpty else { return }

        for chunkStart in stride(from: 0, to: documents.count, by: 500) {
            let chunk = documents[chunkStart..<min(chunkStart + 500, documents.count)]
            let batch = db.batch()
            for doc in chunk {
                batch.deleteDocument(doc.reference)
            }
            try? await batch.commit()
        }
    }

    // MARK: - Notable moment tracking
    /// Records the most recent emotionally-significant exchange on the
    /// user document, so a later proactive check-in can reference it
    /// specifically instead of pulling a generic pre-written line.
    func recordNotableMoment(_ text: String, uid: String) async {
        let monthKey = currentMonthKey
        try? await db.collection("users").document(uid).updateData([
            "last_notable_text": text,
            "last_notable_at":   Timestamp(date: Date()),
            "last_notable_used": false,
            "monthly_stats.\(monthKey).notable_count": FieldValue.increment(Int64(1)),
        ])
    }

    // MARK: - Streak detail tracking
    private var currentMonthKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    /// Records today as an active day (safe to call repeatedly — arrayUnion
    /// never creates duplicates) and increments this month's message count.
    /// Called once per sent message, text or voice.
    func recordMessageSent(uid: String) async {
        let today = StreakService.todayString()
        let monthKey = currentMonthKey

        try? await db.collection("users").document(uid).updateData([
            "active_days": FieldValue.arrayUnion([today]),
            "monthly_stats.\(monthKey).messages": FieldValue.increment(Int64(1)),
        ])
    }

    /// Adds elapsed foreground seconds to this month's screen time total.
    /// Called from HomeView when the app backgrounds, passing how long
    /// it had been in the foreground since it last became active.
    func recordScreenTime(seconds: Int, uid: String) async {
        guard seconds > 0 else { return }
        let monthKey = currentMonthKey

        try? await db.collection("users").document(uid).updateData([
            "monthly_stats.\(monthKey).screen_time_seconds": FieldValue.increment(Int64(seconds)),
        ])
    }

    // MARK: - Daily message cap (paywall gating)
    /// Checks whether the free-tier daily message cap has been reached,
    /// and if not, increments the count. Unlike the atomic increments
    /// above, this needs a read-then-write since it must detect a day
    /// change and reset the count rather than just adding to it forever.
    ///
    /// Returns the count AFTER this check (including the increment if
    /// one happened) and whether the message is allowed to proceed.
    /// Call this BEFORE sending a message — if `isAllowed` is false,
    /// don't call the API, don't append the message, present the
    /// paywall instead.
    func checkAndIncrementDailyMessageCount(
        uid: String,
        dailyCap: Int
    ) async -> (count: Int, isAllowed: Bool) {
        let today = StreakService.todayString()
        let docRef = db.collection("users").document(uid)

        do {
            let snapshot = try await docRef.getDocument()
            let currentDate  = snapshot.get("daily_message_date") as? String
            let currentCount = snapshot.get("daily_message_count") as? Int ?? 0

            // Different day (or first ever message) — reset to 1 and allow.
            guard currentDate == today else {
                try await docRef.updateData([
                    "daily_message_count": 1,
                    "daily_message_date":  today,
                ])
                return (1, true)
            }

            // Same day — check against the cap before incrementing.
            guard currentCount < dailyCap else {
                return (currentCount, false)
            }

            let newCount = currentCount + 1
            try await docRef.updateData([
                "daily_message_count": newCount,
                "daily_message_date":  today,
            ])
            return (newCount, true)

        } catch {
            #if DEBUG
            print("⚠️ checkAndIncrementDailyMessageCount error")
            #endif
            return (0, true)
        }
    }

    // MARK: - Device-level daily cap (anti-account-hopping)
    /// A SECOND daily cap, tracked per physical device rather than per
    /// account — stored in its own top-level collection, not tied to
    /// any Firebase uid. This closes the gap where someone creates a
    /// fresh throwaway account (free, instant) purely to reset their
    /// per-account message allowance. The device ID comes from Keychain,
    /// which survives app deletion/reinstall, so a new account on the
    /// SAME device doesn't get a fresh device-level allowance.
    ///
    /// Same read-then-write day-reset logic as the per-account version
    /// above, just keyed by deviceID in a separate collection.
    func checkAndIncrementDeviceMessageCount(
        deviceID: String,
        dailyCap: Int
    ) async -> (count: Int, isAllowed: Bool) {
        let today = StreakService.todayString()
        let docRef = db.collection("device_limits").document(deviceID)

        do {
            let snapshot = try await docRef.getDocument()
            let currentDate  = snapshot.get("daily_message_date") as? String
            let currentCount = snapshot.get("daily_message_count") as? Int ?? 0

            guard currentDate == today else {
                try await docRef.setData([
                    "daily_message_count": 1,
                    "daily_message_date":  today,
                ], merge: true)
                return (1, true)
            }

            guard currentCount < dailyCap else {
                return (currentCount, false)
            }

            let newCount = currentCount + 1
            try await docRef.setData([
                "daily_message_count": newCount,
                "daily_message_date":  today,
            ], merge: true)
            return (newCount, true)

        } catch {
            #if DEBUG
            print("⚠️ checkAndIncrementDeviceMessageCount error")
            #endif
            return (0, true)
        }
    }
}
*/
