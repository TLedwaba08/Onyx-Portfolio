//
//  OnyxDaydreamLines.swift
//  Onyx
//
//  Created on 2026/09/08.
//

//  Deliberately local and instant — no network call. A daydream is a
//  brief, rare visual moment; adding real network latency to it would
//  undercut the whole point (it needs to feel spontaneous, not like
//  it's waiting on something). Memory-aware when possible, since
//  referencing something real is a stronger "he's been paying
//  attention" payoff than a generic line — same reasoning behind
//  everything else built around the memory system.

import Foundation

enum OnyxDaydreamLines {

    /// Generic musings, used when there's no memory to draw from yet
    /// (brand new users) — includes one romcom-flavored line to keep
    /// this tied to his actual established character, not just filler.
    private static let generic: [String] = [
        "just thinking about that one movie scene again",
        "wondering what you're actually doing right now",
        "getting distracted by nothing in particular",
        "having a whole internal monologue about something dumb",
        "not thinking about anything important, don't worry about it",
    ]

    /// Returns a daydream line — memory-based if any active memories
    /// exist, otherwise a generic fallback. Called fresh each time a
    /// daydream triggers, so it naturally varies across occurrences.
    static func random(activeMemories: [String]) -> String {
        if let memory = activeMemories.randomElement() {
            return "hm... \(memory)"
        }
        return generic.randomElement() ?? generic[0]
    }
}
