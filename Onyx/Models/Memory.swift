//
//  Memory.swift
//  Onyx
//
//  Created on 2026/07/31.
//

import Foundation
import FirebaseFirestore

struct Memory: Identifiable, Codable {
    @DocumentID var id: String?
    var content: String
    var category: String
    var mentionCount: Int
    var status: String

    /// "stable" (durable facts — identity, preferences, a genuine
    /// one-time story) or "situational" (time-bound — an ongoing
    /// project, a near-term stressor). Only situational memories are
    /// ever candidates for auto-resolution when stale. Decoded
    /// defensively with a safe default, since memories created before
    /// this field existed won't have it in Firestore at all — matching
    /// the same defensive-decode discipline used elsewhere in this
    /// project for exactly this reason. Defaulting to "stable" is the
    /// deliberately safe choice: an old memory missing this field
    /// should never be auto-resolved just because of when it happened
    /// to be created.
    var durability: String

    /// When this memory was last created OR reconfirmed as still true.
    /// Used by the server-side staleness check — a situational memory
    /// not reconfirmed here in ~30 days becomes eligible for
    /// auto-resolution. Already existed in Firestore and was already
    /// used for sorting in MemoriesService, but was never actually
    /// decoded into this struct until now.
    var lastMentioned: Timestamp?

    enum CodingKeys: String, CodingKey {
        case id
        case content
        case category
        case mentionCount = "mention_count"
        case status
        case durability
        case lastMentioned = "last_mentioned"
    }

    // Custom decoding for the same reason established elsewhere in
    // this project (User, MonthlyStat): a field added after some
    // documents already existed must not fail decoding for those
    // older documents. durability and lastMentioned both need this —
    // any memory created before this update genuinely won't have
    // durability in Firestore at all.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // FIXED — @DocumentID is populated by Firestore's SDK from the
        // document's own path, not from a regular field inside the
        // document's data. Manually decoding "id" here like a normal
        // field overrides that entirely and always returns nil, since
        // there's no actual "id" key in the document's stored data.
        // Every memory ended up sharing the same nil identity, which is
        // exactly why ForEach couldn't tell them apart and every
        // id-dependent action (resolve, forget, markPermanent) was
        // silently failing. Leaving @DocumentID's own property wrapper
        // to populate itself, untouched here, restores the exact
        // behavior that was already working before this custom decoder
        // was added.
        content = try container.decode(String.self, forKey: .content)
        category = try container.decodeIfPresent(String.self, forKey: .category) ?? "recurring_topic"
        mentionCount = try container.decodeIfPresent(Int.self, forKey: .mentionCount) ?? 1
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "active"
        durability = try container.decodeIfPresent(String.self, forKey: .durability) ?? "stable"
        lastMentioned = try container.decodeIfPresent(Timestamp.self, forKey: .lastMentioned)
    }

    init(
        id: String? = nil,
        content: String,
        category: String,
        mentionCount: Int,
        status: String,
        durability: String = "stable",
        lastMentioned: Timestamp? = nil
    ) {
        self.id = id
        self.content = content
        self.category = category
        self.mentionCount = mentionCount
        self.status = status
        self.durability = durability
        self.lastMentioned = lastMentioned
    }
}

/*
import Foundation
import FirebaseFirestore

struct Memory: Identifiable, Codable {
    @DocumentID var id: String?
    var content: String
    var category: String
    var mentionCount: Int
    var status: String

    enum CodingKeys: String, CodingKey {
        case id
        case content
        case category
        case mentionCount = "mention_count"
        case status
    }
}
*/
