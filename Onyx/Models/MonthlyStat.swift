//
//  MonthlyStat.swift
//  Onyx
//
//  Created on 2026/07/31.
//

import Foundation
import FirebaseFirestore

/// Per-month usage stats — messages sent and screen time, in seconds.
/// Keyed by "yyyy-MM" on User.monthlyStats so each month is naturally
/// isolated without needing any reset/cleanup logic.
struct MonthlyStat: Codable, Equatable {
    var messages: Int
    var screenTimeSeconds: Int
    var notableCount: Int

    enum CodingKeys: String, CodingKey {
        case messages
        case screenTimeSeconds = "screen_time_seconds"
        case notableCount      = "notable_count"
    }

    static let empty = MonthlyStat(messages: 0, screenTimeSeconds: 0, notableCount: 0)

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        messages          = try container.decodeIfPresent(Int.self, forKey: .messages) ?? 0
        screenTimeSeconds = try container.decodeIfPresent(Int.self, forKey: .screenTimeSeconds) ?? 0
        notableCount      = try container.decodeIfPresent(Int.self, forKey: .notableCount) ?? 0
    }

    init(messages: Int, screenTimeSeconds: Int, notableCount: Int) {
        self.messages = messages
        self.screenTimeSeconds = screenTimeSeconds
        self.notableCount = notableCount
    }
}
