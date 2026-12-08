//
//  MemoryConsolidationService.swift
//  Onyx
//
//  Created on 2026/07/31.
//

import Foundation
import FirebaseFirestore
import FirebaseFunctions

@MainActor
final class MemoryConsolidationService {

    private let db = Firestore.firestore()
    private lazy var functions = Functions.functions()

    // CHANGED from weekly to daily — weekly created a real, reported
    // staleness problem: memories resolved mid-conversation could keep
    // getting injected as if still current for up to 7 days before the
    // next run caught up. Daily is still far from per-message
    // (genuinely cheap at real usage scale, per earlier cost analysis),
    // while being meaningfully more responsive to actual conversation.
    private let consolidationInterval: TimeInterval = 24 * 3600

    /// Call from HomeView's app-foreground handling, alongside the
    /// existing proactive-message check. Silently does nothing if not
    /// enough time has passed yet, or if the call fails — this is a
    /// background enrichment step, not something that should ever
    /// interrupt or block the user's actual experience.
    ///
    /// Returns whether consolidation actually ran, so the caller can
    /// decide whether to refresh its own cached memory list afterward.
    @discardableResult
    func checkAndRunIfDue(uid: String) async -> Bool {
        guard let user = try? await db.collection("users")
            .document(uid).getDocument(as: User.self)
        else { return false }

        if let lastRun = user.lastMemoryConsolidationAt?.dateValue() {
            let elapsed = Date().timeIntervalSince(lastRun)
            guard elapsed >= consolidationInterval else { return false }
        }

        do {
            _ = try await functions.httpsCallable("consolidateMemories").call([:])
            try? await db.collection("users").document(uid).updateData([
                "last_memory_consolidation_at": Timestamp(date: Date())
            ])
            return true
        } catch {
            #if DEBUG
            print("⚠️ consolidateMemories call failed")
            #endif
            return false
        }
    }
}

/*
//  Client-triggered, not a fixed server-side schedule — checked on
//  app-open, mirroring ProactiveMessageService's exact pattern. This
//  means cost scales with genuine engagement rather than total
//  registered users: a churned account that never reopens the app
//  never triggers this at all.

import Foundation
import FirebaseFirestore
import FirebaseFunctions

@MainActor
final class MemoryConsolidationService {

    private let db = Firestore.firestore()
    private lazy var functions = Functions.functions()

    // Weekly, not daily — pattern/recurrence detection needs time to
    // accumulate between runs. Running this every single day would burn
    // LLM calls without much new signal having built up in between.
    private let consolidationInterval: TimeInterval = 7 * 24 * 3600

    /// Call from HomeView's app-foreground handling, alongside the
    /// existing proactive-message check. Silently does nothing if not
    /// enough time has passed yet, or if the call fails — this is a
    /// background enrichment step, not something that should ever
    /// interrupt or block the user's actual experience.
    func checkAndRunIfDue(uid: String) async {
        guard let user = try? await db.collection("users")
            .document(uid).getDocument(as: User.self)
        else { return }

        if let lastRun = user.lastMemoryConsolidationAt?.dateValue() {
            let elapsed = Date().timeIntervalSince(lastRun)
            guard elapsed >= consolidationInterval else { return }
        }
        // nil lastRun means this has never run for this user before —
        // proceed, since there's no prior run to measure elapsed time against.

        do {
            _ = try await functions.httpsCallable("consolidateMemories").call([:])
            try? await db.collection("users").document(uid).updateData([
                "last_memory_consolidation_at": Timestamp(date: Date())
            ])
        } catch {
            #if DEBUG
            print("⚠️ consolidateMemories call failed")
            #endif
        }
    }
}
*/
