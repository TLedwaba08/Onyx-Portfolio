//
//  TypewriterText.swift
//  Onyx
//
//  Created on 2026/06/21.
//

//  REBUILT — now types the prefix itself out character-by-character
//  first (previously it just appeared instantly, fully formed), then
//  hands off into the existing rotating-suffix loop once the prefix
//  has fully typed. The prefix only ever types once and then stays
//  fixed for the rest of the animation's lifetime — only the suffix
//  portion continues to type/hold/backspace/cycle.

import SwiftUI

struct TypewriterText: View {
    let prefix: String
    let rotatingSuffixes: [String]
    let font: Font
    let kerning: CGFloat
    let color: Color
    let isTargetFinished: Binding<Bool>?
    let startTrigger: Bool
    var showCursorWhenDone: Bool = false

    @State private var displayedPrefix: String = ""
    @State private var displayedSuffix: String = ""
    @State private var currentIndex: Int = 0
    @State private var cursorOpacity: Double = 1
    @State private var animationTask: Task<Void, Never>?

    private let typingSpeed: Double = 0.12
    private let backspaceSpeed: Double = 0.07
    private let holdDuration: Double = 1.88

    var body: some View {
        HStack(spacing: 0) {
            Text(displayedPrefix + displayedSuffix)
                .font(font)
                .kerning(kerning)
                .foregroundColor(color)

            Text("_")
                .font(font)
                .kerning(kerning)
                .foregroundColor(color.opacity(0.7))
                .opacity(cursorOpacity)
        }
        .onAppear {
            startBlinking()
            if startTrigger { startAnimation() }
        }
        .onChange(of: startTrigger) { _, newValue in
            if newValue { startAnimation() }
        }
        .onDisappear {
            animationTask?.cancel()
        }
    }

    private func startBlinking() {
        withAnimation(
            .easeInOut(duration: 0.5)
            .repeatForever(autoreverses: true)
        ) {
            cursorOpacity = 0
        }
    }

    private func startAnimation() {
        guard !rotatingSuffixes.isEmpty else { return }
        animationTask?.cancel()

        animationTask = Task {
            // Types the prefix itself first, once — stays fixed for
            // the rest of the animation once complete, never backspaced.
            for char in prefix {
                guard !Task.isCancelled else { return }
                await MainActor.run { displayedPrefix.append(char) }
                try? await Task.sleep(nanoseconds: UInt64(typingSpeed * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }

            while !Task.isCancelled {
                let word = rotatingSuffixes[currentIndex]

                for char in word {
                    guard !Task.isCancelled else { return }
                    await MainActor.run { displayedSuffix.append(char) }
                    try? await Task.sleep(nanoseconds: UInt64(typingSpeed * 1_000_000_000))
                }
                guard !Task.isCancelled else { return }

                // Fires once, after the very first word finishes typing —
                // matches the original signal used elsewhere (e.g. to
                // reveal the buttons below once the tagline has landed).
                if currentIndex == 0 {
                    await MainActor.run { isTargetFinished?.wrappedValue = true }
                }

                try? await Task.sleep(nanoseconds: UInt64(holdDuration * 1_000_000_000))
                guard !Task.isCancelled else { return }

                for _ in word {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        if !displayedSuffix.isEmpty {
                            displayedSuffix.removeLast()
                        }
                    }
                    try? await Task.sleep(nanoseconds: UInt64(backspaceSpeed * 1_000_000_000))
                }
                guard !Task.isCancelled else { return }

                currentIndex = (currentIndex + 1) % rotatingSuffixes.count
            }
        }
    }
}
