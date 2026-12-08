//
//  CharacterStage.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Daydream trigger notification
// PROMOTED from debug-only to a real production mechanism — daydream
// no longer runs on a continuous background schedule (see removed
// startDaydreamScheduler below for why), it's now triggered exactly
// once, right at app-open, from HomeView's existing reconciliation
// chain alongside the notification-reaction and new-day greeting. The
// debug button in SettingsView still uses this same notification to
// manually test it on demand.
extension Notification.Name {
    static let onyxTriggerDaydream = Notification.Name("onyxTriggerDaydream")
}

// MARK: - Bouncing Dots (daydream indicator)
private struct BouncingDotsView: View {
    @State private var animate = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(0.4))
                    .frame(width: 5, height: 5)
                    .offset(y: animate ? -4 : 0)
                    .animation(
                        .easeInOut(duration: 0.5)
                            .repeatForever(autoreverses: true)
                            .delay(Double(i) * 0.15),
                        value: animate
                    )
            }
        }
        .onAppear { animate = true }
    }
}

// MARK: - Character Stage
struct CharacterStage: View {

    @ObservedObject var viewModel: ChatViewModel

    @State private var opacity: Double = 1.0
    @State private var thinkingOpacity: Double = 1.0

    @State private var displayState: CharacterDisplayState = .idle
    @State private var idleDebounceTask: Task<Void, Never>?

    @State private var isReacting = false
    @State private var reactingOpensMouth = true
    @State private var isDaydreaming = false
    @State private var daydreamText: String? = nil
    @State private var daydreamAutoEndTask: Task<Void, Never>?
    @State private var reactingTask: Task<Void, Never>?

    @State private var lastTapTime: Date = .distantPast
    @State private var isInTapCooldown = false
    private let tapCooldown: TimeInterval = 0.6

    @EnvironmentObject var settings: UserSettings

    private var rawDisplayState: CharacterDisplayState {
        if viewModel.voiceState == .errored { return .errored }
        if viewModel.isListening             { return .listening }
        if viewModel.isSpeaking              { return .speaking }
        if viewModel.isLoading               { return .thinking }
        return .idle
    }

    private var effectiveDisplayState: CharacterDisplayState {
        if rawDisplayState != .idle { return rawDisplayState }
        if isReacting    { return .reacting }
        if isDaydreaming { return .daydreaming }
        return .idle
    }

    private var statusText: String {
        switch displayState {
        case .errored:     return "...huh?"
        case .listening:   return "listening..."
        case .speaking:    return "speaking..."
        case .thinking:    return viewModel.lastSendWasVoice ? "thinking..." : "texting..."
        case .reacting:    return "chill"
        case .daydreaming: return "pondering..."
        case .idle:        return "present, unfortunately"
        }
    }

    private var isActive: Bool {
        displayState != .idle
    }

    private func startIdlePulse() {
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
            opacity = 0.35
        }
    }

    private func startThinkingPulse() {
        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
            thinkingOpacity = 0.35
        }
    }

    private func applyState(_ newState: CharacterDisplayState) {
        idleDebounceTask?.cancel()

        if newState == .idle {
            idleDebounceTask = Task {
                try? await Task.sleep(nanoseconds: 180_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { displayState = .idle }
            }
        } else {
            displayState = newState
        }
    }

    // MARK: - Tap handling
    private func handleTap() {
        guard rawDisplayState == .idle, !isInTapCooldown else { return }

        isInTapCooldown = true
        Task {
            try? await Task.sleep(nanoseconds: UInt64(tapCooldown * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run { isInTapCooldown = false }
        }

        if isDaydreaming {
            daydreamAutoEndTask?.cancel()
            let text = OnyxDaydreamLines.random(activeMemories: viewModel.activeMemories)
            OnyxSoundPlayer.playRandomTap()

            // Smooth, natural spring for the resulting body-shift as the
            // reserved row grows to fit the revealed text — this is now
            // treated as an intentional motion, not something to hide.
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                daydreamText = text
            }

            daydreamAutoEndTask = Task {
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                        isDaydreaming = false
                        daydreamText = nil
                    }
                }
            }
        } else {
            let soundType = OnyxSoundPlayer.playRandomTap()
            reactingOpensMouth = (soundType == .openMouth)
            reactingTask?.cancel()
            isReacting = true
            reactingTask = Task {
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { isReacting = false }
            }
        }
    }

    // MARK: - Daydream trigger
    // REMOVED the continuous background scheduler that used to run
    // every 20-40 seconds while the character was merely .idle — that
    // included brief natural pauses WITHIN an active conversation
    // (right after stopping a recording, waiting for a reply to
    // start), not just genuine "user stepped away" moments, which is
    // why daydreaming sometimes fired mid-conversation and read as
    // jarring rather than a genuine discovery. Daydream is now only
    // ever triggered from HomeView's app-open reconciliation chain
    // (see .onReceive below), exactly once per open, mutually
    // exclusive with the notification-reaction and new-day greeting.

    @MainActor
    private func triggerDaydream() async {
        guard rawDisplayState == .idle, !isDaydreaming else { return }

        // Smooth spring into the daydream state — the dots appearing
        // grows the reserved row slightly, and this animates that shift
        // naturally rather than snapping.
        withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
            isDaydreaming = true
            daydreamText = nil
        }

        let duration = Double.random(in: 4...8)
        daydreamAutoEndTask?.cancel()
        daydreamAutoEndTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) {
                    isDaydreaming = false
                    daydreamText = nil
                }
            }
        }
    }

    // MARK: - Thought bubble
    // No fixed height — the row now genuinely grows/shrinks based on
    // content (nothing, small dots, or the larger revealed-text bubble),
    // and that size change is what withAnimation above is smoothing
    // into a natural spring motion, rather than fighting it with a
    // locked height like earlier attempts did.
    private var thoughtBubbleOverlay: some View {
        Group {
            if let text = daydreamText {
                Text(text)
                    .font(.system(size: 11, weight: .light, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 220)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.06))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.1), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            } else if isDaydreaming {
                BouncingDotsView()
                    .transition(.opacity)
            }
        }
    }

    private var indicatorColor: Color {
        if viewModel.voiceState == .errored { return Color(hex: "#FF6B6B") }
        if displayState == .reacting { return Color(hex: "#FFA94D") }
        if isActive { return Color(hex: "#7CFF8A") }
        return Color(hex: "#555555")
    }

    var body: some View {
        VStack(spacing: 73) {

            VStack(spacing: 10) {
                thoughtBubbleOverlay

                OnyxCharacter(
                    displayState: displayState,
                    voiceOutput: viewModel.voiceOutput,
                    reactingOpensMouth: reactingOpensMouth
                )
                    .contentShape(Rectangle())
                    .onTapGesture { handleTap() }
            }

            VStack(spacing: 8.5) {

                Text(settings.nickname)
                    .font(.custom("Georgia", size: 22))
                    .fontWeight(.light)
                    .kerning(6)
                    .textCase(.uppercase)
                    .foregroundColor(Color.white.opacity(0.7))

                HStack(spacing: 6) {

                    Circle()
                        .fill(indicatorColor)
                        .frame(width: isActive ? 6 : 5, height: isActive ? 6 : 5)
                        .opacity(isActive ? 1 : opacity)
                        .animation(.easeInOut(duration: 0.35), value: isActive)
                        .onAppear { startIdlePulse() }
                        .onChange(of: isActive) {
                            if isActive {
                                opacity = 1
                            } else {
                                opacity = 1
                                startIdlePulse()
                            }
                        }

                    Text(statusText)
                        .font(.system(size: 11, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.onyxMuted)
                        .opacity(displayState == .thinking ? thinkingOpacity : 1)
                        .animation(.easeInOut, value: statusText)
                        .onChange(of: displayState) { _, state in
                            if state == .thinking {
                                startThinkingPulse()
                            } else {
                                thinkingOpacity = 1
                            }
                        }
                }
            }
        }
        .onChange(of: effectiveDisplayState) { _, newState in
            applyState(newState)
        }
        .onAppear {
            applyState(effectiveDisplayState)
        }
        .onReceive(NotificationCenter.default.publisher(for: .onyxTriggerDaydream)) { _ in
            Task { await triggerDaydream() }
        }
    }
}


/*
import SwiftUI

// MARK: - Character Stage
struct CharacterStage: View {

    @ObservedObject var viewModel: ChatViewModel

    @State private var opacity: Double = 1.0
    @State private var thinkingOpacity: Double = 1.0

    // Debounced display state — prevents single-frame idle flashes
    // when transitioning between listening → thinking → speaking.
    // The raw computed state can drop to idle for one render cycle
    // between state changes; this holds the previous active state
    // briefly so the character never visibly flickers through idle.
    @State private var displayState: CharacterDisplayState = .idle
    @State private var idleDebounceTask: Task<Void, Never>?

    @EnvironmentObject var settings: UserSettings

    // Raw computed state — what the character logically should show
    // right now based on viewModel. Errored always wins.
    private var rawDisplayState: CharacterDisplayState {
        if viewModel.voiceState == .errored { return .errored }
        if viewModel.isListening             { return .listening }
        if viewModel.isSpeaking              { return .speaking }
        if viewModel.isLoading               { return .thinking }
        return .idle
    }

    private var statusText: String {
        switch displayState {
        case .errored:   return "...huh?"
        case .listening: return "listening..."
        case .speaking:  return "speaking..."
        case .thinking:  return "thinking..."
        case .idle:      return "present, unfortunately"
        }
    }

    private var isActive: Bool {
        displayState != .idle
    }

    private func startIdlePulse() {
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
            opacity = 0.35
        }
    }

    private func startThinkingPulse() {
        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
            thinkingOpacity = 0.35
        }
    }

    // Updates the debounced display state.
    // Active states apply immediately — no delay.
    // Idle is debounced: only commits after 180ms with no other
    // state arriving, which covers the gap between state transitions.
    private func applyState(_ newState: CharacterDisplayState) {
        idleDebounceTask?.cancel()

        if newState == .idle {
            idleDebounceTask = Task {
                try? await Task.sleep(nanoseconds: 180_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run { displayState = .idle }
            }
        } else {
            displayState = newState
        }
    }

    var body: some View {
        VStack(spacing: 73) {

            OnyxCharacter(displayState: displayState, voiceOutput: viewModel.voiceOutput)

            VStack(spacing: 8.5) {

                Text(settings.nickname)
                    .font(.custom("Georgia", size: 22))
                    .fontWeight(.light)
                    .kerning(6)
                    .textCase(.uppercase)
                    .foregroundColor(Color.white.opacity(0.7))

                HStack(spacing: 6) {

                    Circle()
                        .fill(
                            viewModel.voiceState == .errored
                                ? Color(hex: "#FF6B6B")
                                : (isActive ? Color(hex: "#7CFF8A") : Color(hex: "#555555"))
                        )
                        .frame(width: isActive ? 6 : 5, height: isActive ? 6 : 5)
                        .opacity(isActive ? 1 : opacity)
                        .animation(.easeInOut(duration: 0.35), value: isActive)
                        .onAppear { startIdlePulse() }
                        .onChange(of: isActive) {
                            if isActive {
                                opacity = 1
                            } else {
                                opacity = 1
                                startIdlePulse()
                            }
                        }

                    Text(statusText)
                        .font(.system(size: 11, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.onyxMuted)
                        .opacity(displayState == .thinking ? thinkingOpacity : 1)
                        .animation(.easeInOut, value: statusText)
                        .onChange(of: displayState) { _, state in
                            if state == .thinking {
                                startThinkingPulse()
                            } else {
                                thinkingOpacity = 1
                            }
                        }
                }
            }
        }
        // Watch the raw state and apply debounced updates.
        .onChange(of: rawDisplayState) { _, newState in
            applyState(newState)
        }
        .onAppear {
            applyState(rawDisplayState)
        }
    }
}
*/
