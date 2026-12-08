//
//  MemoriesService.swift
//  Onyx
//
//  Created on 2026/07/31.
//

import Foundation
import FirebaseFirestore

final class MemoriesService {

    private let db = Firestore.firestore()

    private func memoriesRef(for uid: String) -> CollectionReference {
        db.collection("users").document(uid).collection("memories")
    }

    /// Fetches active memories only — resolved/forgotten ones never
    /// surface here, matching the two-tier control design: "that's not
    /// it anymore" hides something from view without erasing history,
    /// "forget this" is a genuine hard delete.
    func fetchActiveMemories(uid: String) async -> [Memory] {
        guard let snapshot = try? await memoriesRef(for: uid)
            .whereField("status", isEqualTo: "active")
            .order(by: "last_mentioned", descending: true)
            .getDocuments()
        else { return [] }

        return snapshot.documents.compactMap { doc -> Memory? in
            let data = doc.data()

            guard let content = data["content"] as? String else { return nil }

            return Memory(
                id: doc.documentID,
                content: content,
                category: data["category"] as? String ?? "recurring_topic",
                mentionCount: data["mention_count"] as? Int ?? 1,
                status: data["status"] as? String ?? "active",
                durability: data["durability"] as? String ?? "stable",
                lastMentioned: data["last_mentioned"] as? Timestamp
            )
        }
    }

    /// "keep this always" — explicitly marks a memory as durably
    /// stable, protecting it from ever being auto-resolved by the
    /// staleness check server-side.
    func markPermanent(memoryId: String, uid: String) async {
        try? await memoriesRef(for: uid).document(memoryId).updateData([
            "durability": "stable"
        ])
    }

    /// "that's not it anymore" — the situation changed, so Onyx should
    /// stop treating this as current. Keeps the record (status flips to
    /// resolved) rather than deleting outright.
    func markResolved(memoryId: String, uid: String) async {
        try? await memoriesRef(for: uid).document(memoryId).updateData([
            "status": "resolved"
        ])
    }

    /// "forget this" — genuine hard delete, no trace kept.
    func forget(memoryId: String, uid: String) async {
        try? await memoriesRef(for: uid).document(memoryId).delete()
    }

    /// Writes a single memory directly, bypassing the LLM consolidation
    /// pipeline entirely — used for the one memory a user volunteers
    /// during onboarding, where there's no conversation history yet
    /// for consolidateMemories to classify from. Durability defaults
    /// to "stable": something someone chooses to share about
    /// themselves upfront is a self-identified fact, not a fleeting
    /// situational detail, so it should never become an
    /// auto-resolution candidate.
    func addMemory(content: String, uid: String) async {
        let data: [String: Any] = [
            "content": content,
            "category": "self_introduced",
            "mention_count": 1,
            "status": "active",
            "durability": "stable",
            "last_mentioned": Timestamp(date: Date())
        ]
        _ = try? await memoriesRef(for: uid).addDocument(data: data)
    }

    /// Full permanent wipe of EVERY memory (active and resolved
    /// alike), used by the "clear chat and memory" action.
    func deleteAll(uid: String) async {
        guard let snapshot = try? await memoriesRef(for: uid).getDocuments() else { return }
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
}

/*
import Foundation
import FirebaseFirestore

final class MemoriesService {

    private let db = Firestore.firestore()

    private func memoriesRef(for uid: String) -> CollectionReference {
        db.collection("users").document(uid).collection("memories")
    }

    /// Fetches active memories only — resolved/forgotten ones never
    /// surface here, matching the two-tier control design: "that's not
    /// it anymore" hides something from view without erasing history,
    /// "forget this" is a genuine hard delete.
    func fetchActiveMemories(uid: String) async -> [Memory] {
        guard let snapshot = try? await memoriesRef(for: uid)
            .whereField("status", isEqualTo: "active")
            .order(by: "last_mentioned", descending: true)
            .getDocuments()
        else { return [] }

        return snapshot.documents.compactMap { try? $0.data(as: Memory.self) }
    }

    /// "that's not it anymore" — the situation changed, so Onyx should
    /// stop treating this as current. Keeps the record (status flips to
    /// resolved) rather than deleting outright, since the user is saying
    /// something changed, not that they want no trace of it at all.
    func markResolved(memoryId: String, uid: String) async {
        try? await memoriesRef(for: uid).document(memoryId).updateData([
            "status": "resolved"
        ])
    }

    /// "forget this" — genuine hard delete, no trace kept. This is the
    /// control that makes the whole feature safe to ship: without it,
    /// an inaccurate or unwanted inference has no way to actually go
    /// away, which is what turns "companion who remembers" into
    /// "surveillance with a personality."
    func forget(memoryId: String, uid: String) async {
        try? await memoriesRef(for: uid).document(memoryId).delete()
    }
}
*/
