//
//  StreakPill.swift
//  Onyx
//
//  Created on 2026/06/14.
// 

import SwiftUI

struct StreakPill: View {
    var streakCounter: Int
    var isCheckedInToday: Bool
    var onTap: () -> Void = {}

    private var tier: StreakService.FlameTier {
        StreakService.FlameTier.forStreak(streakCounter)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: isCheckedInToday ? "flame.fill" : "flame")
                    .font(.system(size: 14 * tier.scale))
                    .foregroundStyle(
                        isCheckedInToday
                            ? AnyShapeStyle(
                                LinearGradient(colors: tier.colors, startPoint: .bottom, endPoint: .top)
                              )
                            : AnyShapeStyle(Color.gray)
                    )
                    .shadow(
                        color: isCheckedInToday ? tier.colors.last?.opacity(0.6) ?? .clear : .clear,
                        radius: tier.glowRadius
                    )
                    .symbolEffect(.bounce, value: streakCounter)

                // fixedSize prevents the number from ever being truncated
                // or compressed — it always renders at its natural width,
                // and the pill grows to fit it via minWidth below rather
                // than a hardcoded width that breaks on 3+ digit streaks.
                Text("\(streakCounter)")
                    .font(.system(size: 16, weight: .light, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.3))
                    .kerning(0.5)
                    .fixedSize()
            }
            // minWidth keeps short streaks looking consistent with the
            // original design, but lets the pill expand naturally once
            // content (e.g. a 3-digit streak) needs more room than that.
            .frame(minWidth: 48, minHeight: 38)
            .padding(.vertical, 2)
            .padding(.horizontal, 13)
            .onyxGlassBackground(in: Capsule())
        }
        .animation(.snappy, value: isCheckedInToday)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: tier.scale)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: streakCounter)
    }
}

#Preview {
    VStack(spacing: 20) {
        StreakPill(streakCounter: 3,   isCheckedInToday: true)
        StreakPill(streakCounter: 10,  isCheckedInToday: true)
        StreakPill(streakCounter: 20,  isCheckedInToday: true)
        StreakPill(streakCounter: 88,  isCheckedInToday: true)
        StreakPill(streakCounter: 365, isCheckedInToday: true)
        StreakPill(streakCounter: 12,  isCheckedInToday: false)
    }
    .padding()
    .background(Color.black)
}

/*
import SwiftUI

struct StreakPill: View {
    var streakCounter: Int
    var isCheckedInToday: Bool
    var onTap: () -> Void = {}

    private var tier: StreakService.FlameTier {
        StreakService.FlameTier.forStreak(streakCounter)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: isCheckedInToday ? "flame.fill" : "flame")
                    .font(.system(size: 16 * tier.scale))
                    .foregroundStyle(
                        isCheckedInToday
                            ? AnyShapeStyle(
                                LinearGradient(colors: tier.colors, startPoint: .bottom, endPoint: .top)
                              )
                            : AnyShapeStyle(Color.gray)
                    )
                    .shadow(
                        color: isCheckedInToday ? tier.colors.last?.opacity(0.6) ?? .clear : .clear,
                        radius: tier.glowRadius
                    )
                    .symbolEffect(.bounce, value: streakCounter)

                // fixedSize prevents the number from ever being truncated
                // or compressed — it always renders at its natural width,
                // and the pill grows to fit it via minWidth below rather
                // than a hardcoded width that breaks on 3+ digit streaks.
                Text("\(streakCounter)")
                    .font(.system(size: 18, weight: .light, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.3))
                    .kerning(0.5)
                    .fixedSize()
            }
            // minWidth keeps short streaks looking consistent with the
            // original design, but lets the pill expand naturally once
            // content (e.g. a 3-digit streak) needs more room than that.
            .frame(minWidth: 48, minHeight: 38)
            .padding(.vertical, 2)
            .padding(.horizontal, 13)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .fill(Color.white.opacity(0.04))
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
            )
        }
        .animation(.snappy, value: isCheckedInToday)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: tier.scale)
        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: streakCounter)
    }
}

#Preview {
    VStack(spacing: 20) {
        StreakPill(streakCounter: 3,   isCheckedInToday: true)
        StreakPill(streakCounter: 10,  isCheckedInToday: true)
        StreakPill(streakCounter: 20,  isCheckedInToday: true)
        StreakPill(streakCounter: 88,  isCheckedInToday: true)
        StreakPill(streakCounter: 365, isCheckedInToday: true)
        StreakPill(streakCounter: 12,  isCheckedInToday: false)
    }
    .padding()
    .background(Color.black)
}
*/
