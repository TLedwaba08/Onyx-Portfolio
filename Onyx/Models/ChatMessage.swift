//
//  ChatMessage.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import Foundation
import FirebaseFirestore

// MARK: - Chat Message Model
struct ChatMessage: Identifiable, Codable {

    var id:     String
    let text:   String
    let time:   String
    let isUser: Bool
    var createdAt: Timestamp

    /// True if this Onyx reply was flagged as emotionally significant —
    /// something worth following up on later (a hard day, a big worry,
    /// something heavy). Set by parsing a hidden marker the model appends
    /// to its own response — never true for user messages.
    var isNotable: Bool = false

    /// True if the user has pinned this message to keep easy access to
    /// it — capped at a small number app-wide (enforced in
    /// ChatViewModel, not here), since messages older than the loaded
    /// history window otherwise become unreachable with no pagination
    /// yet in place.
    var isPinned: Bool = false

    enum CodingKeys: String, CodingKey {
        case id
        case text
        case time
        case isUser    = "is_user"
        case createdAt = "created_at"
        case isNotable = "is_notable"
        case isPinned  = "is_pinned"
    }

    init(text: String, time: String, isUser: Bool, isNotable: Bool = false, isPinned: Bool = false) {
        self.id        = UUID().uuidString
        self.text      = text
        self.time      = time
        self.isUser    = isUser
        self.createdAt = Timestamp(date: Date())
        self.isNotable = isNotable
        self.isPinned  = isPinned
    }

    // MARK: - Custom decoding with defensive defaults
    // FIXES the same class of bug found and fixed in User.swift: Swift's
    // auto-synthesized Codable does NOT apply a property's declared
    // default value when a key is missing from the decoded data — only
    // when constructing the struct directly in code. Any message saved
    // BEFORE isNotable or isPinned existed in this struct simply doesn't
    // have that key in its Firestore document, and without this custom
    // decoder, the ENTIRE message would fail to decode, breaking
    // loadHistory() for the whole conversation rather than just that
    // one field. Only genuinely core fields present since the very
    // first message ever saved (id, text, time, isUser, createdAt) are
    // decoded as required.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(String.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        time = try container.decode(String.self, forKey: .time)
        isUser = try container.decode(Bool.self, forKey: .isUser)
        createdAt = try container.decode(Timestamp.self, forKey: .createdAt)

        isNotable = try container.decodeIfPresent(Bool.self, forKey: .isNotable) ?? false
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
    }
}

/*
import Foundation
import FirebaseFirestore

// MARK: - Chat Message Model
struct ChatMessage: Identifiable, Codable {

    var id:     String
    let text:   String
    let time:   String
    let isUser: Bool
    var createdAt: Timestamp

    /// True if this Onyx reply was flagged as emotionally significant —
    /// something worth following up on later (a hard day, a big worry,
    /// something heavy). Set by parsing a hidden marker the model appends
    /// to its own response — never true for user messages.
    var isNotable: Bool = false

    enum CodingKeys: String, CodingKey {
        case id
        case text
        case time
        case isUser    = "is_user"
        case createdAt = "created_at"
        case isNotable = "is_notable"
    }

    init(text: String, time: String, isUser: Bool, isNotable: Bool = false) {
        self.id        = UUID().uuidString
        self.text      = text
        self.time      = time
        self.isUser    = isUser
        self.createdAt = Timestamp(date: Date())
        self.isNotable = isNotable
    }
}
*/
