//
//  IntroView.swift
//  Onyx
//
//  Created on 2026/06/21.
//

import SwiftUI

struct IntroView: View {
    var onContinue: () -> Void = {}

    private let lines: [(text: String, delay: Double)] = [
        ("you're early.", 1.0),
        ("let's get this over with.", 2.0),
        ("i'm onyx.", 3.0),
        ("i'll help.", 4.0),
    ]

    @State private var activeIndex: Int = -1
    @State private var shownUpTo: Int   = -1
    @State private var buttonVisible    = false

    var body: some View {
        ZStack {
            Color.onyxBG.ignoresSafeArea()

            VStack(spacing: 0) {

                OnyxCharacter(displayState: .listening)
                    .padding(.top, 56)

                Spacer()

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        if i <= shownUpTo {
                            Text(line.text)
                                .font(.system(size: 14, weight: .light, design: .monospaced))
                                .kerning(2)
                                .foregroundColor(
                                    i == activeIndex
                                        ? Color.white.opacity(0.9)
                                        : Color.white.opacity(0.2)
                                )
                                .animation(.easeInOut(duration: 0.3), value: activeIndex)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.bottom, 44)

                AuthButton(label: "continue", action: onContinue)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 52)
                    .opacity(buttonVisible ? 1 : 0)
                    .offset(y: buttonVisible ? 0 : 10)
                    .animation(.easeOut(duration: 0.4), value: buttonVisible)
            }
        }
        .onAppear { startSequence() }
    }

    private func startSequence() {
        for (i, line) in lines.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + line.delay) {
                shownUpTo  = i
                activeIndex = i
            }
        }
        let lastDelay = (lines.last?.delay ?? 0) + 0.8
        DispatchQueue.main.asyncAfter(deadline: .now() + lastDelay) {
            buttonVisible = true
        }
    }
}

#Preview {
    IntroView()
}

/*
import SwiftUI

struct IntroView: View {
    var onContinue: () -> Void = {}

    // Lines Onyx "reads" — each has a delay before it becomes the active line.
    // Active = white. Previous = dim. Upcoming = invisible.
    private let lines: [(text: String, delay: Double)] = [
        ("you're early.", 1.0),
        ("let's get this over with.", 2.0),
        ("i'm onyx.", 3.0),
        ("i'll help.", 4.0),
    ]

    @State private var activeIndex: Int = -1  // -1 = nothing shown yet
    @State private var shownUpTo: Int   = -1  // highest index revealed so far
    @State private var buttonVisible    = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            SpaceBackground(placement: .bottomCenter)
                .ignoresSafeArea()
                .opacity(0.3)

            VStack(spacing: 0) {

                // Character — static idle
                OnyxCharacter(displayState: .listening)
                    .background(Color.black)
                    .padding(.top, 56)

                Spacer()

                // Lines — lyric-style
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        if i <= shownUpTo {
                            Text(line.text)
                                .font(.system(size: 14, weight: .light, design: .monospaced))
                                .kerning(2)
                                .foregroundColor(
                                    i == activeIndex
                                        ? Color.white.opacity(0.9)   // currently active — bright
                                        : Color.white.opacity(0.2)   // already passed — dimmed
                                )
                                .animation(.easeInOut(duration: 0.3), value: activeIndex)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28)
                .padding(.bottom, 44)

                // Continue
                AuthButton(label: "continue", action: onContinue)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 52)
                    .opacity(buttonVisible ? 1 : 0)
                    .offset(y: buttonVisible ? 0 : 10)
                    .animation(.easeOut(duration: 0.4), value: buttonVisible)
            }
        }
        .onAppear { startSequence() }
    }

    private func startSequence() {
        for (i, line) in lines.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + line.delay) {
                shownUpTo  = i
                activeIndex = i
            }
        }
        // Button appears after last line settles
        let lastDelay = (lines.last?.delay ?? 0) + 0.8
        DispatchQueue.main.asyncAfter(deadline: .now() + lastDelay) {
            buttonVisible = true
        }
    }
}

#Preview {
    IntroView()
}
*/
