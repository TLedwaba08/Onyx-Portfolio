//
//  OnyxCharacter.swift
//  Onyx
//
//  Created on 2026/06/14.
//8

import SwiftUI
import Combine

// MARK: - Onyx Line Art Character
struct OnyxCharacter: View {
    var displayState: CharacterDisplayState = .idle
    var voiceOutput: VoiceOutputManager? = nil

    // Set per-tap based on which sound is actually playing — "yeah"
    // and "what" are real short words (small mouth movement fits),
    // "hmmm" is a closed-mouth hum and shouldn't visibly open the
    // mouth at all. Defaults to true so callers that don't set this
    // explicitly (nothing currently) still get the old behavior.
    var reactingOpensMouth: Bool = true

    @State private var phase: Double = 0
    @State private var mouthOpenAmount: CGFloat = 0

    // Blink state
    @State private var isBlinking = false
    @State private var blinkTask: Task<Void, Never>?

    // Thinking drift
    @State private var pupilOffset: CGSize = .zero
    @State private var thinkingDriftTask: Task<Void, Never>?

    // Censor glyphs
    @State private var censorGlyphs: String = "@#$%&!"
    private let glyphPool = Array("@#$%&!?*x§¤")

    private let frequency: Double = 5.5

    var body: some View {
        ZStack {
            CharacterSVG(
                opacity: 1.0,
                displayState: displayState,
                mouthOpenAmount: mouthOpenAmount,
                isBlinking: isBlinking,
                pupilOffset: pupilOffset,
                censorGlyphs: censorGlyphs
            )
            .frame(width: 325, height: 430)
            .mask(HStack(spacing: 0) { Rectangle(); Color.clear })

            CharacterSVG(
                opacity: 0.32,
                displayState: displayState,
                mouthOpenAmount: mouthOpenAmount,
                isBlinking: isBlinking,
                pupilOffset: pupilOffset,
                censorGlyphs: censorGlyphs
            )
            .frame(width: 325, height: 430)
            .mask(HStack(spacing: 0) { Color.clear; Rectangle() })

            LinearGradient(
                stops: [
                    .init(color: .clear,               location: 0.00),
                    .init(color: .white.opacity(0.18),  location: 0.12),
                    .init(color: .white.opacity(0.32),  location: 0.50),
                    .init(color: .white.opacity(0.18),  location: 0.88),
                    .init(color: .clear,               location: 1.00),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(width: 1)
        }
        .frame(width: 260, height: 350)
        // 60fps ticker for mouth animation
        .onReceive(
            Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()
        ) { _ in
            updateMouth()
        }
        .onChange(of: displayState) { _, newState in
            handleStateChange(newState)
        }
        .onAppear {
            handleStateChange(displayState)
        }
    }

    // MARK: - Mouth update
    private func updateMouth() {
        // Brief, fixed pose during reacting — not audio-driven. Closed-
        // mouth sounds ("hmmm") keep the target at 0, so the mouth
        // never visibly opens for those. Open-mouth sounds ("yeah",
        // "what") get a small, appropriately-sized amount — reduced
        // from an earlier version that opened noticeably too wide for
        // what's meant to represent a single short word, not speech.
        if displayState == .reacting {
            let target: CGFloat = reactingOpensMouth ? 0.18 : 0
            let alpha: CGFloat = 0.3
            mouthOpenAmount = mouthOpenAmount * (1 - alpha) + target * alpha
            return
        }

        guard displayState == .speaking,
              let vo = voiceOutput,
              vo.isSpeaking else {
            // Glide mouth closed smoothly
            if mouthOpenAmount > 0.01 {
                mouthOpenAmount *= 0.80
            } else {
                mouthOpenAmount = 0
            }
            return
        }

        // Advance sine phase
        phase += frequency / 60.0 * (2 * .pi)

        // Word boundary level from VoiceOutputManager drives amplitude.
        // Sine wave adds natural micro-variation on top of the level signal
        // so the mouth isn't just a flat open/close but has realistic flutter.
        let level  = Double(vo.smoothedLevel)
        let sine   = sin(phase) * 0.3 + 0.7      // 0.4...1.0 — keeps mouth mostly open while talking
        let target = CGFloat(level * sine)

        // Smooth toward target — prevents stutter on rapid level changes
        let alpha: CGFloat = target > mouthOpenAmount ? 0.45 : 0.30  // opens faster than it closes
        mouthOpenAmount = mouthOpenAmount * (1 - alpha) + target * alpha
        mouthOpenAmount = min(max(mouthOpenAmount, 0), 1)
    }

    // MARK: - State change handling
    private func handleStateChange(_ state: CharacterDisplayState) {
        blinkTask?.cancel()
        thinkingDriftTask?.cancel()
        // FIXED — cancelling blinkTask could previously land mid-blink
        // (between isBlinking=true and the follow-up isBlinking=false),
        // leaving isBlinking permanently stuck at true — eyes visibly
        // closed while speaking, until some later state change happened
        // to reset it. Always reset explicitly here so there's never a
        // window where a stale "eyes closed" state survives.
        isBlinking = false

        switch state {
        case .errored:
            pupilOffset = .zero
            startGlyphCycle()

        case .speaking:
            startBlinkLoop()
            withAnimation(.easeOut(duration: 0.2)) { pupilOffset = .zero }

        case .listening:
            withAnimation(.easeOut(duration: 0.25)) { pupilOffset = .zero }
            startBlinkLoop()

        case .thinking:
            startBlinkLoop()
            startThinkingDrift()

        case .idle:
            // CHANGED — previously never blinked at all while idle,
            // which is likely a real contributor to the "static
            // picture" feeling on the home screen. Now blinks the same
            // as every other state.
            pupilOffset = .zero
            startBlinkLoop()

        case .reacting:
            // Direct eye contact — looking straight at the viewer reads
            // as more genuinely present/engaged than glancing to the
            // side, which felt like looking away rather than reacting
            // to being tapped.
            withAnimation(.easeOut(duration: 0.12)) {
                pupilOffset = .zero
            }

        case .daydreaming:
            startDaydreamDrift()
        }
    }

    // MARK: - Daydream drift
    /// Slower and wider than the thinking-drift pattern — meant to
    /// read as genuinely distracted/far away, distinct from actively
    /// processing something.
    private func startDaydreamDrift() {
        thinkingDriftTask = Task {
            let positions: [CGSize] = [
                CGSize(width: -4, height: -2.5),
                CGSize(width: 4, height: -2),
                CGSize(width: -3, height: 1.5),
            ]
            var i = 0
            while !Task.isCancelled {
                let target = positions[i % positions.count]
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 1.6)) {
                        pupilOffset = target
                    }
                }
                i += 1
                let hold = Double.random(in: 1.8...2.6)
                try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
            }
        }
    }

    // MARK: - Blink loop
    private func startBlinkLoop() {
        blinkTask = Task {
            while !Task.isCancelled {
                let wait = Double.random(in: 2.2...4.5)
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await MainActor.run { isBlinking = true }
                try? await Task.sleep(nanoseconds: 110_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { isBlinking = false }
            }
        }
    }

    // MARK: - Thinking drift
    private func startThinkingDrift() {
        thinkingDriftTask = Task {
            let positions: [CGSize] = [
                CGSize(width: -3, height: -1),
                CGSize(width: -3.5, height: 0.5),
                CGSize(width: -2.5, height: -0.5),
            ]
            var i = 0
            while !Task.isCancelled {
                let target = positions[i % positions.count]
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.9)) {
                        pupilOffset = target
                    }
                }
                i += 1
                let hold = Double.random(in: 1.1...1.8)
                try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
            }
        }
    }

    // MARK: - Glyph cycle
    private func startGlyphCycle() {
        censorGlyphs = String((0..<5).map { _ in glyphPool.randomElement()! })
        func tick(remaining: Int) {
            guard remaining > 0, displayState == .errored else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                censorGlyphs = String((0..<5).map { _ in glyphPool.randomElement()! })
                tick(remaining: remaining - 1)
            }
        }
        tick(remaining: 11)
    }
}

#Preview {
    OnyxCharacter(displayState: .speaking)
        .background(Color.black)
}

/*
import SwiftUI
import Combine

// MARK: - Onyx Line Art Character
struct OnyxCharacter: View {
    var displayState: CharacterDisplayState = .idle
    var voiceOutput: VoiceOutputManager? = nil

    @State private var phase: Double = 0
    @State private var mouthOpenAmount: CGFloat = 0

    // Blink state
    @State private var isBlinking = false
    @State private var blinkTask: Task<Void, Never>?

    // Thinking drift
    @State private var pupilOffset: CGSize = .zero
    @State private var thinkingDriftTask: Task<Void, Never>?

    // Censor glyphs
    @State private var censorGlyphs: String = "@#$%&!"
    private let glyphPool = Array("@#$%&!?*x§¤")

    private let frequency: Double = 5.5

    var body: some View {
        ZStack {
            CharacterSVG(
                opacity: 1.0,
                displayState: displayState,
                mouthOpenAmount: mouthOpenAmount,
                isBlinking: isBlinking,
                pupilOffset: pupilOffset,
                censorGlyphs: censorGlyphs
            )
            .frame(width: 325, height: 430)
            .mask(HStack(spacing: 0) { Rectangle(); Color.clear })

            CharacterSVG(
                opacity: 0.3,
                displayState: displayState,
                mouthOpenAmount: mouthOpenAmount,
                isBlinking: isBlinking,
                pupilOffset: pupilOffset,
                censorGlyphs: censorGlyphs
            )
            .frame(width: 325, height: 430)
            .mask(HStack(spacing: 0) { Color.clear; Rectangle() })

            LinearGradient(
                stops: [
                    .init(color: .clear,               location: 0.00),
                    .init(color: .white.opacity(0.18),  location: 0.12),
                    .init(color: .white.opacity(0.32),  location: 0.50),
                    .init(color: .white.opacity(0.18),  location: 0.88),
                    .init(color: .clear,               location: 1.00),
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(width: 1)
        }
        .frame(width: 265, height: 375)
        // 60fps ticker for mouth animation
        .onReceive(
            Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()
        ) { _ in
            updateMouth()
        }
        .onChange(of: displayState) { _, newState in
            handleStateChange(newState)
        }
        .onAppear {
            handleStateChange(displayState)
        }
    }

    // MARK: - Mouth update
    private func updateMouth() {
        guard displayState == .speaking,
              let vo = voiceOutput,
              vo.isSpeaking else {
            // Glide mouth closed smoothly
            if mouthOpenAmount > 0.01 {
                mouthOpenAmount *= 0.80
            } else {
                mouthOpenAmount = 0
            }
            return
        }

        // Advance sine phase
        phase += frequency / 60.0 * (2 * .pi)

        // Word boundary level from VoiceOutputManager drives amplitude.
        // Sine wave adds natural micro-variation on top of the level signal
        // so the mouth isn't just a flat open/close but has realistic flutter.
        let level  = Double(vo.smoothedLevel)
        let sine   = sin(phase) * 0.3 + 0.7      // 0.4...1.0 — keeps mouth mostly open while talking
        let target = CGFloat(level * sine)

        // Smooth toward target — prevents stutter on rapid level changes
        let alpha: CGFloat = target > mouthOpenAmount ? 0.45 : 0.30  // opens faster than it closes
        mouthOpenAmount = mouthOpenAmount * (1 - alpha) + target * alpha
        mouthOpenAmount = min(max(mouthOpenAmount, 0), 1)
    }

    // MARK: - State change handling
    private func handleStateChange(_ state: CharacterDisplayState) {
        blinkTask?.cancel()
        thinkingDriftTask?.cancel()

        switch state {
        case .errored:
            pupilOffset = .zero
            startGlyphCycle()

        case .speaking:
            startBlinkLoop()
            withAnimation(.easeOut(duration: 0.2)) { pupilOffset = .zero }

        case .listening:
            withAnimation(.easeOut(duration: 0.25)) { pupilOffset = .zero }
            startBlinkLoop()

        case .thinking:
            startBlinkLoop()
            startThinkingDrift()

        case .idle:
            isBlinking  = false
            pupilOffset = .zero
        }
    }

    // MARK: - Blink loop
    private func startBlinkLoop() {
        blinkTask = Task {
            while !Task.isCancelled {
                let wait = Double.random(in: 2.2...4.5)
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await MainActor.run { isBlinking = true }
                try? await Task.sleep(nanoseconds: 110_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { isBlinking = false }
            }
        }
    }

    // MARK: - Thinking drift
    private func startThinkingDrift() {
        thinkingDriftTask = Task {
            let positions: [CGSize] = [
                CGSize(width: -3, height: -1),
                CGSize(width: -3.5, height: 0.5),
                CGSize(width: -2.5, height: -0.5),
            ]
            var i = 0
            while !Task.isCancelled {
                let target = positions[i % positions.count]
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.9)) {
                        pupilOffset = target
                    }
                }
                i += 1
                let hold = Double.random(in: 1.1...1.8)
                try? await Task.sleep(nanoseconds: UInt64(hold * 1_000_000_000))
            }
        }
    }

    // MARK: - Glyph cycle
    private func startGlyphCycle() {
        censorGlyphs = String((0..<5).map { _ in glyphPool.randomElement()! })
        func tick(remaining: Int) {
            guard remaining > 0, displayState == .errored else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                censorGlyphs = String((0..<5).map { _ in glyphPool.randomElement()! })
                tick(remaining: remaining - 1)
            }
        }
        tick(remaining: 11)
    }
}

#Preview {
    OnyxCharacter(displayState: .speaking)
        .background(Color.black)
}
*/
