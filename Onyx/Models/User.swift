//
//  User.swift
//  Onyx
//
//  Created on 2026/06/26.
//

import Foundation
import FirebaseFirestore

struct User: Identifiable, Codable, Equatable {

    // MARK: - Core identity
    @DocumentID var id: String?
    let uid:   String
    let email: String

    // MARK: - Names
    var yourName: String
    var onyxNickname: String

    // MARK: - Onboarding
    var hasCompletedOnboarding: Bool
    var hasConsentedToAISharing: Bool = false

    // MARK: - Streak
    var lastActiveDay: String?
    var streakCount: Int
    var longestStreak: Int = 0
    var activeDays: [String] = []
    var monthlyStats: [String: MonthlyStat] = [:]
    var lastMilestoneShown: Int = 0

    // MARK: - Proactive contact tracking
    var lastOpenedAt: Timestamp?
    var lastNotableText: String?
    var lastNotableAt: Timestamp?
    var lastNotableUsed: Bool = false

    // MARK: - Pending proactive message
    var pendingProactiveMessage: String?
    var pendingProactiveSetAt: Timestamp?

    // MARK: - Daily message cap (paywall gating)
    var dailyMessageCount: Int = 0
    var dailyMessageDate: String?

    // MARK: - Memory consolidation tracking
    var lastMemoryConsolidationAt: Timestamp?

    // MARK: - First-message tracking (for suggested questions)
    var hasSentFirstMessage: Bool = false

    /// The last date (yyyy-MM-dd) a new-day greeting was actually sent.
    /// Deliberately separate from dailyMessageDate — that field only
    /// reflects the USER'S OWN messages, so it never updates just from
    /// Onyx greeting first. Without this separate field, seeing the
    /// greeting without replying meant the eligibility check still read
    /// "hasn't messaged today" on the very next open, firing again.
    var lastGreetingDate: String?

    /// The last date (yyyy-MM-dd) the grace-period acknowledgment was
    /// actually shown in chat. Same underlying issue as
    /// lastGreetingDate: gracePeriodJustUsed gets recomputed fresh from
    /// activeDays every single time checkAndUpdateStreak runs, with no
    /// memory of having already shown it — meaning it could genuinely
    /// re-fire on a completely separate, later app open, not just from
    /// concurrent/overlapping calls (which a re-entrancy guard alone
    /// can't prevent). This gates the actual in-chat message to once
    /// per calendar day, independent of how many times the underlying
    /// flag gets recomputed as true.
    var lastGraceAcknowledgedDate: String?

    /// The last date (yyyy-MM-dd) a Daily Check-in message was actually
    /// scheduled/sent. Same underlying flaw as the greeting had before
    /// its fix: handleAppBackgrounded only checked dailyMessageDate
    /// (has the USER sent a message today), with no memory of "have I
    /// already sent a check-in today" independent of a reply. That
    /// meant every background→foreground cycle without an actual reply
    /// in between could schedule and deliver another check-in message,
    /// repeating indefinitely until the user finally responded.
    var lastProactiveMessageSentDate: String?

    // MARK: - Timestamps
    var createdAt: Timestamp
    var updatedAt: Timestamp

    // MARK: - Firestore field keys
    enum CodingKeys: String, CodingKey {
        case id
        case uid
        case email
        case yourName            = "your_name"
        case onyxNickname        = "onyx_nickname"
        case hasCompletedOnboarding = "has_completed_onboarding"
        case hasConsentedToAISharing = "has_consented_to_ai_sharing"
        case lastActiveDay       = "last_active_day"
        case streakCount         = "streak_count"
        case longestStreak       = "longest_streak"
        case activeDays          = "active_days"
        case monthlyStats        = "monthly_stats"
        case lastMilestoneShown  = "last_milestone_shown"
        case lastOpenedAt        = "last_opened_at"
        case lastNotableText     = "last_notable_text"
        case lastNotableAt       = "last_notable_at"
        case lastNotableUsed     = "last_notable_used"
        case pendingProactiveMessage = "pending_proactive_message"
        case pendingProactiveSetAt   = "pending_proactive_set_at"
        case dailyMessageCount   = "daily_message_count"
        case dailyMessageDate    = "daily_message_date"
        case lastMemoryConsolidationAt = "last_memory_consolidation_at"
        case hasSentFirstMessage = "has_sent_first_message"
        case lastGreetingDate    = "last_greeting_date"
        case lastGraceAcknowledgedDate = "last_grace_acknowledged_date"
        case lastProactiveMessageSentDate = "last_proactive_message_sent_date"
        case createdAt           = "created_at"
        case updatedAt           = "updated_at"
    }

    // MARK: - Custom decoding with defensive defaults
    // FIXES a real, recurring class of bug: Swift's auto-synthesized
    // Codable does NOT apply a property's declared default value when
    // a key is missing from the decoded data — that only happens when
    // constructing the struct directly in code (e.g. User.new()). Any
    // document created before a given field existed simply doesn't
    // have that key in Firestore, and without this custom decoder, the
    // ENTIRE User document fails to decode, cascading into every
    // feature that depends on fetching it successfully. Every field
    // with a declared default below is decoded defensively with
    // decodeIfPresent, exactly mirroring MonthlyStat's own custom
    // decoder built earlier for the same underlying reason. Only
    // genuinely core fields (uid, email, createdAt, updatedAt) that
    // should always exist from the moment a document is first created
    // are decoded as required.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decodeIfPresent(String.self, forKey: .id)
        uid = try container.decode(String.self, forKey: .uid)
        email = try container.decode(String.self, forKey: .email)

        yourName = try container.decodeIfPresent(String.self, forKey: .yourName) ?? ""
        onyxNickname = try container.decodeIfPresent(String.self, forKey: .onyxNickname) ?? "Onyx"

        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        hasConsentedToAISharing = try container.decodeIfPresent(Bool.self, forKey: .hasConsentedToAISharing) ?? false

        lastActiveDay = try container.decodeIfPresent(String.self, forKey: .lastActiveDay)
        streakCount = try container.decodeIfPresent(Int.self, forKey: .streakCount) ?? 0
        longestStreak = try container.decodeIfPresent(Int.self, forKey: .longestStreak) ?? 0
        activeDays = try container.decodeIfPresent([String].self, forKey: .activeDays) ?? []
        monthlyStats = try container.decodeIfPresent([String: MonthlyStat].self, forKey: .monthlyStats) ?? [:]
        lastMilestoneShown = try container.decodeIfPresent(Int.self, forKey: .lastMilestoneShown) ?? 0

        lastOpenedAt = try container.decodeIfPresent(Timestamp.self, forKey: .lastOpenedAt)
        lastNotableText = try container.decodeIfPresent(String.self, forKey: .lastNotableText)
        lastNotableAt = try container.decodeIfPresent(Timestamp.self, forKey: .lastNotableAt)
        lastNotableUsed = try container.decodeIfPresent(Bool.self, forKey: .lastNotableUsed) ?? false

        pendingProactiveMessage = try container.decodeIfPresent(String.self, forKey: .pendingProactiveMessage)
        pendingProactiveSetAt = try container.decodeIfPresent(Timestamp.self, forKey: .pendingProactiveSetAt)

        dailyMessageCount = try container.decodeIfPresent(Int.self, forKey: .dailyMessageCount) ?? 0
        dailyMessageDate = try container.decodeIfPresent(String.self, forKey: .dailyMessageDate)

        lastMemoryConsolidationAt = try container.decodeIfPresent(Timestamp.self, forKey: .lastMemoryConsolidationAt)
        hasSentFirstMessage = try container.decodeIfPresent(Bool.self, forKey: .hasSentFirstMessage) ?? false
        lastGreetingDate = try container.decodeIfPresent(String.self, forKey: .lastGreetingDate)
        lastGraceAcknowledgedDate = try container.decodeIfPresent(String.self, forKey: .lastGraceAcknowledgedDate)
        lastProactiveMessageSentDate = try container.decodeIfPresent(String.self, forKey: .lastProactiveMessageSentDate)

        createdAt = try container.decode(Timestamp.self, forKey: .createdAt)
        updatedAt = try container.decode(Timestamp.self, forKey: .updatedAt)
    }

    // MARK: - Memberwise init (still needed for User.new() and Equatable/direct construction)
    init(
        id: String? = nil,
        uid: String,
        email: String,
        yourName: String,
        onyxNickname: String,
        hasCompletedOnboarding: Bool,
        hasConsentedToAISharing: Bool = false,
        lastActiveDay: String? = nil,
        streakCount: Int,
        longestStreak: Int = 0,
        activeDays: [String] = [],
        monthlyStats: [String: MonthlyStat] = [:],
        lastMilestoneShown: Int = 0,
        lastOpenedAt: Timestamp? = nil,
        lastNotableText: String? = nil,
        lastNotableAt: Timestamp? = nil,
        lastNotableUsed: Bool = false,
        pendingProactiveMessage: String? = nil,
        pendingProactiveSetAt: Timestamp? = nil,
        dailyMessageCount: Int = 0,
        dailyMessageDate: String? = nil,
        lastMemoryConsolidationAt: Timestamp? = nil,
        hasSentFirstMessage: Bool = false,
        lastGreetingDate: String? = nil,
        lastGraceAcknowledgedDate: String? = nil,
        lastProactiveMessageSentDate: String? = nil,
        createdAt: Timestamp,
        updatedAt: Timestamp
    ) {
        self.id = id
        self.uid = uid
        self.email = email
        self.yourName = yourName
        self.onyxNickname = onyxNickname
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.hasConsentedToAISharing = hasConsentedToAISharing
        self.lastActiveDay = lastActiveDay
        self.streakCount = streakCount
        self.longestStreak = longestStreak
        self.activeDays = activeDays
        self.monthlyStats = monthlyStats
        self.lastMilestoneShown = lastMilestoneShown
        self.lastOpenedAt = lastOpenedAt
        self.lastNotableText = lastNotableText
        self.lastNotableAt = lastNotableAt
        self.lastNotableUsed = lastNotableUsed
        self.pendingProactiveMessage = pendingProactiveMessage
        self.pendingProactiveSetAt = pendingProactiveSetAt
        self.dailyMessageCount = dailyMessageCount
        self.dailyMessageDate = dailyMessageDate
        self.lastMemoryConsolidationAt = lastMemoryConsolidationAt
        self.hasSentFirstMessage = hasSentFirstMessage
        self.lastGreetingDate = lastGreetingDate
        self.lastGraceAcknowledgedDate = lastGraceAcknowledgedDate
        self.lastProactiveMessageSentDate = lastProactiveMessageSentDate
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    // MARK: - Convenience init for new users
    static func new(uid: String, email: String) -> User {
        User(
            uid: uid,
            email: email,
            yourName: "",
            onyxNickname: "Onyx",
            hasCompletedOnboarding: false,
            hasConsentedToAISharing: false,
            streakCount: 0,
            createdAt: Timestamp(date: Date()),
            updatedAt: Timestamp(date: Date())
        )
    }

    // MARK: - Firestore dictionary
    func asDictionary() -> [String: Any] {
        [
            "uid":                       uid,
            "email":                     email,
            "your_name":                 yourName,
            "onyx_nickname":             onyxNickname,
            "has_completed_onboarding":  hasCompletedOnboarding,
            "has_consented_to_ai_sharing": hasConsentedToAISharing,
            "last_active_day":           lastActiveDay as Any,
            "streak_count":              streakCount,
            "longest_streak":            longestStreak,
            "active_days":               activeDays,
            "last_milestone_shown":      lastMilestoneShown,
            "last_opened_at":            lastOpenedAt as Any,
            "last_notable_text":         lastNotableText as Any,
            "last_notable_at":           lastNotableAt as Any,
            "last_notable_used":         lastNotableUsed,
            "pending_proactive_message": pendingProactiveMessage as Any,
            "pending_proactive_set_at":  pendingProactiveSetAt as Any,
            "daily_message_count":       dailyMessageCount,
            "daily_message_date":        dailyMessageDate as Any,
            "last_memory_consolidation_at": lastMemoryConsolidationAt as Any,
            "has_sent_first_message":    hasSentFirstMessage,
            "last_greeting_date":        lastGreetingDate as Any,
            "last_grace_acknowledged_date": lastGraceAcknowledgedDate as Any,
            "last_proactive_message_sent_date": lastProactiveMessageSentDate as Any,
            "created_at":                createdAt,
            "updated_at":                updatedAt,
        ]
    }
}

/*
import Foundation
import FirebaseFirestore

struct User: Identifiable, Codable, Equatable {

    // MARK: - Core identity
    @DocumentID var id: String?
    let uid:   String
    let email: String

    // MARK: - Names
    var yourName: String
    var onyxNickname: String

    // MARK: - Onboarding
    var hasCompletedOnboarding: Bool
    var hasConsentedToAISharing: Bool = false

    // MARK: - Streak
    var lastActiveDay: String?
    var streakCount: Int
    var longestStreak: Int = 0
    var activeDays: [String] = []
    var monthlyStats: [String: MonthlyStat] = [:]
    var lastMilestoneShown: Int = 0

    // MARK: - Proactive contact tracking
    var lastOpenedAt: Timestamp?
    var lastNotableText: String?
    var lastNotableAt: Timestamp?
    var lastNotableUsed: Bool = false

    // MARK: - Pending proactive message
    var pendingProactiveMessage: String?
    var pendingProactiveSetAt: Timestamp?

    // MARK: - Daily message cap (paywall gating)
    var dailyMessageCount: Int = 0
    var dailyMessageDate: String?

    // MARK: - Memory consolidation tracking
    var lastMemoryConsolidationAt: Timestamp?

    // MARK: - First-message tracking (for suggested questions)
    var hasSentFirstMessage: Bool = false

    // MARK: - Timestamps
    var createdAt: Timestamp
    var updatedAt: Timestamp

    // MARK: - Firestore field keys
    enum CodingKeys: String, CodingKey {
        case id
        case uid
        case email
        case yourName            = "your_name"
        case onyxNickname        = "onyx_nickname"
        case hasCompletedOnboarding = "has_completed_onboarding"
        case hasConsentedToAISharing = "has_consented_to_ai_sharing"
        case lastActiveDay       = "last_active_day"
        case streakCount         = "streak_count"
        case longestStreak       = "longest_streak"
        case activeDays          = "active_days"
        case monthlyStats        = "monthly_stats"
        case lastMilestoneShown  = "last_milestone_shown"
        case lastOpenedAt        = "last_opened_at"
        case lastNotableText     = "last_notable_text"
        case lastNotableAt       = "last_notable_at"
        case lastNotableUsed     = "last_notable_used"
        case pendingProactiveMessage = "pending_proactive_message"
        case pendingProactiveSetAt   = "pending_proactive_set_at"
        case dailyMessageCount   = "daily_message_count"
        case dailyMessageDate    = "daily_message_date"
        case lastMemoryConsolidationAt = "last_memory_consolidation_at"
        case hasSentFirstMessage = "has_sent_first_message"
        case createdAt           = "created_at"
        case updatedAt           = "updated_at"
    }

    // MARK: - Custom decoding with defensive defaults
    // FIXES a real, recurring class of bug: Swift's auto-synthesized
    // Codable does NOT apply a property's declared default value when
    // a key is missing from the decoded data — that only happens when
    // constructing the struct directly in code (e.g. User.new()). Any
    // document created before a given field existed simply doesn't
    // have that key in Firestore, and without this custom decoder, the
    // ENTIRE User document fails to decode, cascading into every
    // feature that depends on fetching it successfully. Every field
    // with a declared default below is decoded defensively with
    // decodeIfPresent, exactly mirroring MonthlyStat's own custom
    // decoder built earlier for the same underlying reason. Only
    // genuinely core fields (uid, email, createdAt, updatedAt) that
    // should always exist from the moment a document is first created
    // are decoded as required.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decodeIfPresent(String.self, forKey: .id)
        uid = try container.decode(String.self, forKey: .uid)
        email = try container.decode(String.self, forKey: .email)

        yourName = try container.decodeIfPresent(String.self, forKey: .yourName) ?? ""
        onyxNickname = try container.decodeIfPresent(String.self, forKey: .onyxNickname) ?? "Onyx"

        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        hasConsentedToAISharing = try container.decodeIfPresent(Bool.self, forKey: .hasConsentedToAISharing) ?? false

        lastActiveDay = try container.decodeIfPresent(String.self, forKey: .lastActiveDay)
        streakCount = try container.decodeIfPresent(Int.self, forKey: .streakCount) ?? 0
        longestStreak = try container.decodeIfPresent(Int.self, forKey: .longestStreak) ?? 0
        activeDays = try container.decodeIfPresent([String].self, forKey: .activeDays) ?? []
        monthlyStats = try container.decodeIfPresent([String: MonthlyStat].self, forKey: .monthlyStats) ?? [:]
        lastMilestoneShown = try container.decodeIfPresent(Int.self, forKey: .lastMilestoneShown) ?? 0

        lastOpenedAt = try container.decodeIfPresent(Timestamp.self, forKey: .lastOpenedAt)
        lastNotableText = try container.decodeIfPresent(String.self, forKey: .lastNotableText)
        lastNotableAt = try container.decodeIfPresent(Timestamp.self, forKey: .lastNotableAt)
        lastNotableUsed = try container.decodeIfPresent(Bool.self, forKey: .lastNotableUsed) ?? false

        pendingProactiveMessage = try container.decodeIfPresent(String.self, forKey: .pendingProactiveMessage)
        pendingProactiveSetAt = try container.decodeIfPresent(Timestamp.self, forKey: .pendingProactiveSetAt)

        dailyMessageCount = try container.decodeIfPresent(Int.self, forKey: .dailyMessageCount) ?? 0
        dailyMessageDate = try container.decodeIfPresent(String.self, forKey: .dailyMessageDate)

        lastMemoryConsolidationAt = try container.decodeIfPresent(Timestamp.self, forKey: .lastMemoryConsolidationAt)
        hasSentFirstMessage = try container.decodeIfPresent(Bool.self, forKey: .hasSentFirstMessage) ?? false

        createdAt = try container.decode(Timestamp.self, forKey: .createdAt)
        updatedAt = try container.decode(Timestamp.self, forKey: .updatedAt)
    }

    // MARK: - Memberwise init (still needed for User.new() and Equatable/direct construction)
    init(
        id: String? = nil,
        uid: String,
        email: String,
        yourName: String,
        onyxNickname: String,
        hasCompletedOnboarding: Bool,
        hasConsentedToAISharing: Bool = false,
        lastActiveDay: String? = nil,
        streakCount: Int,
        longestStreak: Int = 0,
        activeDays: [String] = [],
        monthlyStats: [String: MonthlyStat] = [:],
        lastMilestoneShown: Int = 0,
        lastOpenedAt: Timestamp? = nil,
        lastNotableText: String? = nil,
        lastNotableAt: Timestamp? = nil,
        lastNotableUsed: Bool = false,
        pendingProactiveMessage: String? = nil,
        pendingProactiveSetAt: Timestamp? = nil,
        dailyMessageCount: Int = 0,
        dailyMessageDate: String? = nil,
        lastMemoryConsolidationAt: Timestamp? = nil,
        hasSentFirstMessage: Bool = false,
        createdAt: Timestamp,
        updatedAt: Timestamp
    ) {
        self.id = id
        self.uid = uid
        self.email = email
        self.yourName = yourName
        self.onyxNickname = onyxNickname
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.hasConsentedToAISharing = hasConsentedToAISharing
        self.lastActiveDay = lastActiveDay
        self.streakCount = streakCount
        self.longestStreak = longestStreak
        self.activeDays = activeDays
        self.monthlyStats = monthlyStats
        self.lastMilestoneShown = lastMilestoneShown
        self.lastOpenedAt = lastOpenedAt
        self.lastNotableText = lastNotableText
        self.lastNotableAt = lastNotableAt
        self.lastNotableUsed = lastNotableUsed
        self.pendingProactiveMessage = pendingProactiveMessage
        self.pendingProactiveSetAt = pendingProactiveSetAt
        self.dailyMessageCount = dailyMessageCount
        self.dailyMessageDate = dailyMessageDate
        self.lastMemoryConsolidationAt = lastMemoryConsolidationAt
        self.hasSentFirstMessage = hasSentFirstMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    // MARK: - Convenience init for new users
    static func new(uid: String, email: String) -> User {
        User(
            uid: uid,
            email: email,
            yourName: "",
            onyxNickname: "Onyx",
            hasCompletedOnboarding: false,
            hasConsentedToAISharing: false,
            streakCount: 0,
            createdAt: Timestamp(date: Date()),
            updatedAt: Timestamp(date: Date())
        )
    }

    // MARK: - Firestore dictionary
    func asDictionary() -> [String: Any] {
        [
            "uid":                       uid,
            "email":                     email,
            "your_name":                 yourName,
            "onyx_nickname":             onyxNickname,
            "has_completed_onboarding":  hasCompletedOnboarding,
            "has_consented_to_ai_sharing": hasConsentedToAISharing,
            "last_active_day":           lastActiveDay as Any,
            "streak_count":              streakCount,
            "longest_streak":            longestStreak,
            "active_days":               activeDays,
            "last_milestone_shown":      lastMilestoneShown,
            "last_opened_at":            lastOpenedAt as Any,
            "last_notable_text":         lastNotableText as Any,
            "last_notable_at":           lastNotableAt as Any,
            "last_notable_used":         lastNotableUsed,
            "pending_proactive_message": pendingProactiveMessage as Any,
            "pending_proactive_set_at":  pendingProactiveSetAt as Any,
            "daily_message_count":       dailyMessageCount,
            "daily_message_date":        dailyMessageDate as Any,
            "last_memory_consolidation_at": lastMemoryConsolidationAt as Any,
            "has_sent_first_message":    hasSentFirstMessage,
            "created_at":                createdAt,
            "updated_at":                updatedAt,
        ]
    }
}
*/


/*
import Foundation
import FirebaseFirestore

struct User: Identifiable, Codable, Equatable {

    // MARK: - Core identity
    @DocumentID var id: String?
    let uid:   String
    let email: String

    // MARK: - Names
    var yourName: String
    var onyxNickname: String

    // MARK: - Onboarding
    var hasCompletedOnboarding: Bool
    var hasConsentedToAISharing: Bool = false

    // MARK: - Streak
    var lastActiveDay: String?
    var streakCount: Int
    var longestStreak: Int = 0
    var activeDays: [String] = []
    var monthlyStats: [String: MonthlyStat] = [:]
    var lastMilestoneShown: Int = 0

    // MARK: - Proactive contact tracking
    var lastOpenedAt: Timestamp?
    var lastNotableText: String?
    var lastNotableAt: Timestamp?
    var lastNotableUsed: Bool = false

    // MARK: - Pending proactive message
    var pendingProactiveMessage: String?
    var pendingProactiveSetAt: Timestamp?

    // MARK: - Daily message cap (paywall gating)
    var dailyMessageCount: Int = 0
    var dailyMessageDate: String?

    // MARK: - Memory consolidation tracking
    /// Precise timestamp of the last time the memory-consolidation
    /// Cloud Function ran for this user — checked client-side (mirroring
    /// lastOpenedAt's role for the proactive-message system) to decide
    /// whether enough time has passed to run it again. nil means it has
    /// never run yet. Client-triggered on app-open rather than a fixed
    /// server-side schedule, specifically so cost scales with genuine
    /// engagement rather than total registered users — an inactive
    /// account never triggers this, since it never opens the app.
    var lastMemoryConsolidationAt: Timestamp?

    // MARK: - Timestamps
    var createdAt: Timestamp
    var updatedAt: Timestamp

    // MARK: - Firestore field keys
    enum CodingKeys: String, CodingKey {
        case id
        case uid
        case email
        case yourName            = "your_name"
        case onyxNickname        = "onyx_nickname"
        case hasCompletedOnboarding = "has_completed_onboarding"
        case hasConsentedToAISharing = "has_consented_to_ai_sharing"
        case lastActiveDay       = "last_active_day"
        case streakCount         = "streak_count"
        case longestStreak       = "longest_streak"
        case activeDays          = "active_days"
        case monthlyStats        = "monthly_stats"
        case lastMilestoneShown  = "last_milestone_shown"
        case lastOpenedAt        = "last_opened_at"
        case lastNotableText     = "last_notable_text"
        case lastNotableAt       = "last_notable_at"
        case lastNotableUsed     = "last_notable_used"
        case pendingProactiveMessage = "pending_proactive_message"
        case pendingProactiveSetAt   = "pending_proactive_set_at"
        case dailyMessageCount   = "daily_message_count"
        case dailyMessageDate    = "daily_message_date"
        case lastMemoryConsolidationAt = "last_memory_consolidation_at"
        case createdAt           = "created_at"
        case updatedAt           = "updated_at"
    }

    // MARK: - Convenience init for new users
    static func new(uid: String, email: String) -> User {
        User(
            uid:                    uid,
            email:                  email,
            yourName:               "",
            onyxNickname:           "Onyx",
            hasCompletedOnboarding: false,
            hasConsentedToAISharing: false,
            lastActiveDay:          nil,
            streakCount:            0,
            longestStreak:          0,
            activeDays:             [],
            monthlyStats:           [:],
            lastMilestoneShown:     0,
            lastOpenedAt:           nil,
            lastNotableText:        nil,
            lastNotableAt:          nil,
            lastNotableUsed:        false,
            pendingProactiveMessage: nil,
            pendingProactiveSetAt:   nil,
            dailyMessageCount:       0,
            dailyMessageDate:        nil,
            lastMemoryConsolidationAt: nil,
            createdAt:              Timestamp(date: Date()),
            updatedAt:              Timestamp(date: Date())
        )
    }

    // MARK: - Firestore dictionary
    func asDictionary() -> [String: Any] {
        [
            "uid":                       uid,
            "email":                     email,
            "your_name":                 yourName,
            "onyx_nickname":             onyxNickname,
            "has_completed_onboarding":  hasCompletedOnboarding,
            "has_consented_to_ai_sharing": hasConsentedToAISharing,
            "last_active_day":           lastActiveDay as Any,
            "streak_count":              streakCount,
            "longest_streak":            longestStreak,
            "active_days":               activeDays,
            "last_milestone_shown":      lastMilestoneShown,
            "last_opened_at":            lastOpenedAt as Any,
            "last_notable_text":         lastNotableText as Any,
            "last_notable_at":           lastNotableAt as Any,
            "last_notable_used":         lastNotableUsed,
            "pending_proactive_message": pendingProactiveMessage as Any,
            "pending_proactive_set_at":  pendingProactiveSetAt as Any,
            "daily_message_count":       dailyMessageCount,
            "daily_message_date":        dailyMessageDate as Any,
            "last_memory_consolidation_at": lastMemoryConsolidationAt as Any,
            "created_at":                createdAt,
            "updated_at":                updatedAt,
        ]
    }
}
*/
