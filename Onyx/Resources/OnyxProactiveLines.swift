//
//  OnyxProactiveLines.swift
//  Onyx
//
//  Created on 2026/07/04.
//

import Foundation

/// Generic pre-written check-in lines — now genuinely a LAST RESORT,
/// used only when there's neither a fresh notable moment nor any active
/// memory to build a contextual message from (e.g. a brand new user).
/// Most real check-ins should now come from the LLM-generated,
/// memory-aware path instead of this pool.
enum OnyxProactiveLines {
    static let generic: [String] = [
        "you've been quiet. sus.",
        "still alive over there?",
        "went a whole day without me. crazy.",
        "figured I'd check. no reason.",
        "you disappeared. rude, but I'll allow it once.",
        "no messages, no updates. concerning honestly.",
        "just making sure you didn't forget about me.",
        "it's been a minute. what's going on.",
        "checking in. don't make it weird.",
    ]

    static func random() -> String {
        generic.randomElement() ?? generic[0]
    }

    /// Rewritten to match "streaks are a fun thing, not a job" — the
    /// old versions leaned into guilt ("it'll be on you," "so is my
    /// faith in you") which cuts against that intent directly. These
    /// keep the same energy of Onyx caring about the bit without
    /// actually pressuring or shaming anyone over a missed day.
    static let streakWarning: [String] = [
        "streak's still going. wild that you've kept this up.",
        "not gonna lie, kind of impressed you're still doing this.",
        "the streak lives another day, apparently.",
        "still here, still counting. no pressure though.",
        "the streak's at a nice number. purely observational.",
        "you're oddly consistent about this. respect.",
        "streak check: still intact, still not a big deal either way.",
        "just flexing that we're still doing this daily thing.",
    ]

    static func randomStreakWarning() -> String {
        streakWarning.randomElement() ?? streakWarning[0]
    }

    /// Said when the automatic one-day grace period saves a streak —
    /// acknowledging it in character rather than silently protecting
    /// it with no comment at all. Local, canned lines rather than a
    /// network call, since this is a small, instant moment, not
    /// something needing genuine contextual generation.
    static let graceUsed: [String] = [
        "missed yesterday. i'll let it slide, this time.",
        "streak almost died there. saved it, don't get used to it.",
        "you skipped a day and the streak survived anyway. lucky.",
        "one grace day, used. spend it wisely, or don't, whatever.",
        "the streak forgives one slip. use it well.",
    ]

    static func randomGraceUsed() -> String {
        graceUsed.randomElement() ?? graceUsed[0]
    }
}
/*
import Foundation

/// Generic pre-written check-in lines — now genuinely a LAST RESORT,
/// used only when there's neither a fresh notable moment nor any active
/// memory to build a contextual message from (e.g. a brand new user).
/// Most real check-ins should now come from the LLM-generated,
/// memory-aware path instead of this pool.
enum OnyxProactiveLines {
    static let generic: [String] = [
        "you've been quiet. sus.",
        "still alive over there?",
        "went a whole day without me. crazy.",
        "figured I'd check. no reason.",
        "you disappeared. rude, but I'll allow it once.",
        "no messages, no updates. concerning honestly.",
        "just making sure you didn't forget about me.",
        "it's been a minute. what's going on.",
        "checking in. don't make it weird.",
    ]

    static func random() -> String {
        generic.randomElement() ?? generic[0]
    }

    /// Rewritten to match "streaks are a fun thing, not a job" — the
    /// old versions leaned into guilt ("it'll be on you," "so is my
    /// faith in you") which cuts against that intent directly. These
    /// keep the same energy of Onyx caring about the bit without
    /// actually pressuring or shaming anyone over a missed day.
    static let streakWarning: [String] = [
        "streak's still going. wild that you've kept this up.",
        "not gonna lie, kind of impressed you're still doing this.",
        "the streak lives another day, apparently.",
        "still here, still counting. no pressure though.",
        "the streak's at a nice number. purely observational.",
        "you're oddly consistent about this. respect.",
        "streak check: still intact, still not a big deal either way.",
        "just flexing that we're still doing this daily thing.",
    ]

    static func randomStreakWarning() -> String {
        streakWarning.randomElement() ?? streakWarning[0]
    }
}
*/
