//
//  StreakService.swift
//  Onyx
//
//  Created on 2026/07/01.
//

import Foundation
import SwiftUI

struct StreakService {

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale     = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func todayString() -> String {
        dateFormatter.string(from: Date())
    }

    /// True if the user has already been active today, given their
    /// stored activeDays.
    static func isCheckedInToday(lastActiveDay: String?) -> Bool {
        lastActiveDay == todayString()
    }

    // MARK: - Streak calculation (derived from activeDays, self-healing)
    /// REBUILT — previously, streak was tracked as a separately
    /// incrementing counter, trusted from its own prior stored value.
    /// A single silently-failed write anywhere in that chain corrupted
    /// the count PERMANENTLY, since nothing ever re-derived it from
    /// real activity again — exactly what caused the reported "shows 5
    /// active days but streak says 1" bug. This version recalculates
    /// the streak fresh from activeDays every single time it's called,
    /// counting consecutive days backward from today (or yesterday, if
    /// today isn't active yet). Any past drift self-heals automatically,
    /// since nothing is trusted from a previous calculation.
    ///
    /// Includes an automatic one-day grace period — a single missed day
    /// doesn't break the streak, matching "streaks should be fun, not
    /// a job." Not limited to occasional use (no cap on how often this
    /// applies) — deliberately generous, consistent with the softer
    /// tone already applied to the streak notification copy.
    /// REBUILT AGAIN — the boolean-only usedGraceDay had a real gap:
    /// a historical missed day never actually disappears from
    /// activeDays, so every future call to this function walks
    /// backward, hits that same permanent gap again, and correctly
    /// reports "grace was used" — forever, once per day, indefinitely.
    /// A "have I acknowledged this TODAY" check (tied to the calendar
    /// date the check runs on) can never actually close this, since
    /// tomorrow is a different "today" for the exact same underlying
    /// gap. Now also returns the SPECIFIC date of the missed day
    /// itself — a fixed, unchanging value tied to the gap, not to
    /// whatever day the calculation happens to run on — so
    /// acknowledgment can be tracked against that exact date
    /// permanently, closing this for good rather than just for a day.
    static func computeStreakFromActiveDays(_ activeDays: [String]) -> (streak: Int, usedGraceDay: Bool, graceDayDate: String?) {
        let activeSet = Set(activeDays)
        let calendar = Calendar.current

        var cursor = Date()
        // If today isn't active yet, start counting from yesterday —
        // the streak should still show as "alive" through today until
        // either extended or the day genuinely passes, not drop to 0
        // just because you haven't opened the app yet today.
        if !activeSet.contains(todayString()) {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }

        var streak = 0
        var graceUsed = false
        var graceDayDate: String? = nil
        var graceAvailable = true

        while true {
            let dateStr = dateFormatter.string(from: cursor)

            if activeSet.contains(dateStr) {
                streak += 1
                guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                cursor = previous
            } else if graceAvailable {
                // Forgive exactly one gap, then keep counting backward
                // through it as if it weren't there.
                graceAvailable = false
                graceUsed = true
                graceDayDate = dateStr
                guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
                cursor = previous
            } else {
                break
            }
        }

        return (streak, graceUsed, graceDayDate)
    }

    // MARK: - Flame tiers
    enum FlameTier {
        case ember      // 1-6 days   — small, dim
        case small      // 7-13 days  — brighter, a bit bigger
        case big        // 14-29 days — hot orange-red, noticeably bigger
        case blazing    // 30+ days   — full glow, largest scale

        static func forStreak(_ count: Int) -> FlameTier {
            switch count {
            case 0...6:   return .ember
            case 7...13:  return .small
            case 14...29: return .big
            default:      return .blazing
            }
        }

        var scale: CGFloat {
            switch self {
            case .ember:   return 0.85
            case .small:   return 1.0
            case .big:     return 1.15
            case .blazing: return 1.3
            }
        }

        var colors: [Color] {
            switch self {
            case .ember:   return [.gray, .orange.opacity(0.6)]
            case .small:   return [.orange.opacity(0.8), .orange]
            case .big:     return [.orange, .red]
            case .blazing: return [.red, .orange, .yellow]
            }
        }

        var glowRadius: CGFloat {
            switch self {
            case .ember:   return 0
            case .small:   return 2
            case .big:     return 5
            case .blazing: return 10
            }
        }
    }

    // MARK: - Milestone detection
    /// REBUILT — previously celebrated every single multiple of 7,
    /// forever (7, 14, 21, 28, 35...), which flattens into the same
    /// beat repeating endlessly rather than actually escalating.
    /// Curated tiers instead, matching the same spirit as Duolingo's
    /// own pacing (and aligned with FlameTier's own boundaries at
    /// 7/14/30) — frequent early on, genuinely spacing out and gaining
    /// real weight for bigger numbers later.
    private static let milestoneTiers = [7, 14, 30, 50, 100, 200, 365, 500, 1000]

    static func hasNewMilestone(streakCount: Int, lastMilestoneShown: Int) -> Bool {
        milestoneTiers.contains(streakCount) && streakCount > lastMilestoneShown
    }

    // MARK: - Month vibe
    static func monthVibe(daysActive: Int, daysElapsedInMonth: Int, notableCount: Int) -> String {
        guard daysElapsedInMonth > 0 else { return "just started" }

        let activityRatio = Double(daysActive) / Double(daysElapsedInMonth)
        let highActivity  = activityRatio >= 0.5
        let highDepth     = notableCount >= 2

        switch (highActivity, highDepth) {
        case (true, true):   return "locked in"
        case (true, false):  return "chilling"
        case (false, true):  return "cameo"
        case (false, false): return "lowkey"
        }
    }
}

/*
import Foundation
import SwiftUI

struct StreakService {

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale     = Locale(identifier: "en_US_POSIX")
        return f
    }()

    static func todayString() -> String {
        dateFormatter.string(from: Date())
    }

    /// Returns the updated streak count and last active day given the
    /// user's current stored values. Call this on every app open.
    ///
    /// Rules:
    /// - Same day as lastActiveDay → no change (already checked in today)
    /// - Yesterday → increment streak
    /// - Anything older → reset streak to 1 (streak broken)
    /// - No lastActiveDay (new user) → start at 1
    static func computeStreak(
        currentStreak: Int,
        lastActiveDay: String?
    ) -> (newStreak: Int, newLastActiveDay: String, didChange: Bool, isCheckedInToday: Bool) {

        let today     = todayString()
        let yesterday = dateFormatter.string(
            from: Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        )

        guard let last = lastActiveDay else {
            // New user — first ever check-in
            return (1, today, true, true)
        }

        if last == today {
            // Already checked in today — no update needed
            return (currentStreak, last, false, true)
        }

        if last == yesterday {
            // Consecutive day — increment
            return (currentStreak + 1, today, true, true)
        }

        // Missed at least one day — streak broken, reset to 1
        return (1, today, true, true)
    }

    /// Whether the user has already checked in today given their stored lastActiveDay.
    static func isCheckedInToday(lastActiveDay: String?) -> Bool {
        lastActiveDay == todayString()
    }

    // MARK: - Flame tiers
    /// How the flame should visually escalate as the streak grows.
    /// Each tier is a meaningfully different look, not just a number
    /// change — the whole point is the flame should feel like it's
    /// actually building toward something.
    enum FlameTier {
        case ember      // 1-6 days   — small, dim
        case small      // 7-13 days  — brighter, a bit bigger
        case big        // 14-29 days — hot orange-red, noticeably bigger
        case blazing    // 30+ days   — full glow, largest scale

        static func forStreak(_ count: Int) -> FlameTier {
            switch count {
            case 0...6:   return .ember
            case 7...13:  return .small
            case 14...29: return .big
            default:      return .blazing
            }
        }

        var scale: CGFloat {
            switch self {
            case .ember:   return 0.85
            case .small:   return 1.0
            case .big:     return 1.15
            case .blazing: return 1.3
            }
        }

        var colors: [Color] {
            switch self {
            case .ember:   return [.gray, .orange.opacity(0.6)]
            case .small:   return [.orange.opacity(0.8), .orange]
            case .big:     return [.orange, .red]
            case .blazing: return [.red, .orange, .yellow]
            }
        }

        var glowRadius: CGFloat {
            switch self {
            case .ember:   return 0
            case .small:   return 2
            case .big:     return 5
            case .blazing: return 10
            }
        }
    }

    // MARK: - Milestone detection
    /// True if the current streak count just crossed a new 7-day
    /// milestone that hasn't been celebrated yet. Called once on app
    /// open — HomeView plays a celebration animation when this is true,
    /// then AuthViewModel records lastMilestoneShown so it doesn't repeat.
    static func hasNewMilestone(streakCount: Int, lastMilestoneShown: Int) -> Bool {
        guard streakCount > 0, streakCount % 7 == 0 else { return false }
        return streakCount > lastMilestoneShown
    }

    // MARK: - Month vibe
    /// A lightweight, purely descriptive label for the month based on
    /// activity level and how many notable (emotionally significant)
    /// moments came up. Deliberately designed so every possible
    /// combination reads as positively-neutral — no quadrant implies a
    /// "good" or "bad" month, just a different flavor of presence.
    /// Single punchy words in Onyx's voice, not statistical phrasing.
    static func monthVibe(daysActive: Int, daysElapsedInMonth: Int, notableCount: Int) -> String {
        guard daysElapsedInMonth > 0 else { return "just started" }

        let activityRatio = Double(daysActive) / Double(daysElapsedInMonth)
        let highActivity  = activityRatio >= 0.5
        let highDepth     = notableCount >= 2

        switch (highActivity, highDepth) {
        case (true, true):   return "locked in"
        case (true, false):  return "chilling"
        case (false, true):  return "cameo"
        case (false, false): return "lowkey"
        }
    }
}
*/
