//
//  NicknameView.swift
//  Onyx
//
//  Created on 2026/06/21.
//

import SwiftUI

struct NicknameView: View {
    var onComplete: (_ yourName: String, _ onyxName: String) -> Void = { _, _ in }
    var initialYourName: String? = nil
    var totalSteps: Int = 4

    @State private var yourName  = ""
    @State private var onyxName  = ""
    @State private var step: Int = 0
    @State private var visible   = false
    @FocusState private var focused: Bool

    private var isSkippingFirstStep: Bool {
        guard let initialYourName else { return false }
        return !initialYourName.isEmpty
    }

    private var displayStepNumber: Int {
        isSkippingFirstStep ? 1 : step + 1
    }

    private var canAdvance: Bool {
        !currentValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var currentValue: String {
        step == 0 ? yourName : onyxName
    }

    private let questions = [
        "what do i call you?",
        "and what do you call me?",
    ]

    private let placeholders = [
        "your name",
        "onyx, nyx…",
    ]

    var body: some View {
        ZStack {
            Color.onyxBG.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                VStack(alignment: .leading, spacing: 0) {

                    Text("\(displayStepNumber) of \(totalSteps)")
                        .font(.system(size: 9, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.18))
                        .padding(.bottom, 28)

                    Text(questions[step])
                        .font(.system(size: 22, weight: .light, design: .monospaced))
                        .kerning(1.5)
                        .foregroundColor(Color.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 40)
                        .id("question-\(step)")
                        .transition(.opacity.combined(with: .offset(y: 6)))

                    VStack(alignment: .leading, spacing: 0) {
                        if step == 0 {
                            TextField("", text: $yourName, prompt:
                                Text(placeholders[0])
                                    .foregroundColor(Color.white.opacity(0.18))
                            )
                            .font(.system(size: 28, weight: .ultraLight, design: .monospaced))
                            .foregroundColor(.white)
                            .kerning(1)
                            .focused($focused)
                            .submitLabel(.next)
                            .onChange(of: yourName) { _, v in
                                if v.count > 20 { yourName = String(v.prefix(20)) }
                            }
                            .onSubmit { if canAdvance { advance() } }
                        } else {
                            TextField("", text: $onyxName, prompt:
                                Text(placeholders[1])
                                    .foregroundColor(Color.white.opacity(0.18))
                            )
                            .font(.system(size: 28, weight: .ultraLight, design: .monospaced))
                            .foregroundColor(.white)
                            .kerning(1)
                            .focused($focused)
                            .submitLabel(.done)
                            .onChange(of: onyxName) { _, v in
                                if v.count > 20 { onyxName = String(v.prefix(20)) }
                            }
                            .onSubmit { if canAdvance { advance() } }
                        }

                        Rectangle()
                            .fill(Color.white.opacity(focused ? 0.35 : 0.1))
                            .frame(height: 1)
                            .padding(.top, 8)
                            .animation(.easeInOut(duration: 0.2), value: focused)
                    }
                    .padding(.bottom, 52)

                    // Custom compact button — matches AuthButton's visual
                    // language (capsule shape, same background fill
                    // treatment) without reusing the shared component
                    // directly, since AuthButton is designed to be
                    // full-width, and this button should stay small and
                    // content-hugging instead.
                    Button(action: advance) {
                        HStack(spacing: 8) {
                            Text(step == 0 ? "next" : "done")
                                .font(.system(size: 13, weight: .light, design: .monospaced))
                                .kerning(2.5)
                                .foregroundColor(
                                    canAdvance
                                        ? Color.white.opacity(0.7)
                                        : Color.white.opacity(0.25)
                                )
                            Image(systemName: "arrow.right")
                                .font(.system(size: 12, weight: .light))
                                .foregroundColor(
                                    canAdvance
                                        ? Color.white.opacity(0.7)
                                        : Color.white.opacity(0.2)
                                )
                        }
                        .padding(.horizontal, 22)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.05))
                        .clipShape(Capsule())
                    }
                    .disabled(!canAdvance)
                    .animation(.easeInOut(duration: 0.2), value: canAdvance)
                }
                .padding(.horizontal, 32)

                Spacer()

                Button {
                    onComplete(initialYourName ?? "you", "Onyx")
                } label: {
                    Text("sort this out later")
                        .font(.system(size: 1, weight: .light, design: .monospaced))
                        .kerning(1.5)
                        .foregroundColor(Color.white.opacity(0.5))
                }
                .padding(.bottom, 44)
            }
            .opacity(visible ? 1 : 0)
        }
        .onAppear {
            if let initialYourName, !initialYourName.isEmpty {
                yourName = initialYourName
                step     = 1
            }
            withAnimation(.easeOut(duration: 0.5).delay(0.15)) { visible = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { focused = true }
        }
    }

    private func advance() {
        let trimmed = currentValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if step == 0 {
            withAnimation(.easeInOut(duration: 0.25)) { step = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
        } else {
            onComplete(
                yourName.trimmingCharacters(in: .whitespacesAndNewlines),
                onyxName.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }
}

#Preview { NicknameView() }

/*
import SwiftUI

struct NicknameView: View {
    // yourName  — what Onyx calls you (saved to UserSettings, drives CharacterStage)
    // onyxName  — what you call Onyx  (shown in HomeView / ChatView nav)
    var onComplete: (_ yourName: String, _ onyxName: String) -> Void = { _, _ in }

    // If Sign in with Apple already provided a real name, skip asking
    // for it entirely — Apple Guideline 4 requires apps not re-prompt
    // for information Sign in with Apple already gave them. When this
    // is non-nil, the flow starts directly at the Onyx-nickname question.
    var initialYourName: String? = nil

    // Passed from OnboardingView — now that consent AND the memories
    // intro also share this same step counter, the total is computed
    // once in one place (OnboardingView) rather than duplicated across
    // three separate views, which is what caused drift before.
    var totalSteps: Int = 4

    @State private var yourName  = ""
    @State private var onyxName  = ""
    @State private var step: Int = 0   // 0 = asking your name, 1 = asking Onyx's name
    @State private var visible   = false
    @FocusState private var focused: Bool

    private var isSkippingFirstStep: Bool {
        guard let initialYourName else { return false }
        return !initialYourName.isEmpty
    }

    private var displayStepNumber: Int {
        isSkippingFirstStep ? 1 : step + 1
    }

    private var canAdvance: Bool {
        !currentValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var currentValue: String {
        step == 0 ? yourName : onyxName
    }

    // Questions in Onyx's voice
    private let questions = [
        "what do i call you?",
        "and what do you call me?",
    ]

    private let placeholders = [
        "your name",
        "onyx, nyx…",
    ]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Very faint background — almost invisible, just enough depth
            SpaceBackground(placement: .centerRight)
                .ignoresSafeArea()
                .opacity(0.12)

            VStack(spacing: 0) {
                Spacer()

                // Content block — centred, no card, just the text
                VStack(alignment: .leading, spacing: 0) {

                    // Step indicator — subtle, top left. totalSteps now
                    // passed in from OnboardingView rather than computed
                    // here, since consent and the memories intro also
                    // need to agree on the same total.
                    Text("\(displayStepNumber) of \(totalSteps)")
                        .font(.system(size: 9, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.18))
                        .padding(.bottom, 28)

                    // Question — large, Onyx's voice
                    Text(questions[step])
                        .font(.system(size: 22, weight: .light, design: .monospaced))
                        .kerning(1.5)
                        .foregroundColor(Color.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 40)
                        .id("question-\(step)") // forces re-render on step change
                        .transition(.opacity.combined(with: .offset(y: 6)))

                    // Input — large, minimal, underline only
                    VStack(alignment: .leading, spacing: 0) {
                        if step == 0 {
                            TextField("", text: $yourName, prompt:
                                Text(placeholders[0])
                                    .foregroundColor(Color.white.opacity(0.18))
                            )
                            .font(.system(size: 28, weight: .ultraLight, design: .monospaced))
                            .foregroundColor(.white)
                            .kerning(1)
                            .focused($focused)
                            .submitLabel(.next)
                            .onChange(of: yourName) { _, v in
                                if v.count > 20 { yourName = String(v.prefix(20)) }
                            }
                            .onSubmit { if canAdvance { advance() } }
                        } else {
                            TextField("", text: $onyxName, prompt:
                                Text(placeholders[1])
                                    .foregroundColor(Color.white.opacity(0.18))
                            )
                            .font(.system(size: 28, weight: .ultraLight, design: .monospaced))
                            .foregroundColor(.white)
                            .kerning(1)
                            .focused($focused)
                            .submitLabel(.done)
                            .onChange(of: onyxName) { _, v in
                                if v.count > 20 { onyxName = String(v.prefix(20)) }
                            }
                            .onSubmit { if canAdvance { advance() } }
                        }

                        // Underline
                        Rectangle()
                            .fill(Color.white.opacity(focused ? 0.35 : 0.1))
                            .frame(height: 1)
                            .padding(.top, 8)
                            .animation(.easeInOut(duration: 0.2), value: focused)
                    }
                    .padding(.bottom, 52)

                    // Action button
                    Button(action: advance) {
                        HStack(spacing: 8) {
                            Text(step == 0 ? "next" : "done")
                                .font(.system(size: 12, weight: .light, design: .monospaced))
                                .kerning(3)
                                .foregroundColor(
                                    canAdvance
                                        ? Color.white.opacity(0.65)
                                        : Color.white.opacity(0.2)
                                )
                            Image(systemName: "arrow.right")
                                .font(.system(size: 11, weight: .ultraLight))
                                .foregroundColor(
                                    canAdvance
                                        ? Color.white.opacity(0.5)
                                        : Color.white.opacity(0.15)
                                )
                        }
                    }
                    .disabled(!canAdvance)
                    .animation(.easeInOut(duration: 0.2), value: canAdvance)
                }
                .padding(.horizontal, 32)

                Spacer()

                // Skip
                Button {
                    onComplete(initialYourName ?? "you", "Onyx")
                } label: {
                    Text("sort this out later")
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .kerning(1.5)
                        .foregroundColor(Color.white.opacity(0.15))
                }
                .padding(.bottom, 44)
            }
            .opacity(visible ? 1 : 0)
        }
        .onAppear {
            // If Apple already gave us a real name, use it directly and
            // start on the Onyx-nickname question — never show the
            // "what do i call you" prompt at all in this case.
            if let initialYourName, !initialYourName.isEmpty {
                yourName = initialYourName
                step     = 1
            }
            withAnimation(.easeOut(duration: 0.5).delay(0.15)) { visible = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { focused = true }
        }
    }

    private func advance() {
        let trimmed = currentValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if step == 0 {
            withAnimation(.easeInOut(duration: 0.25)) { step = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
        } else {
            onComplete(
                yourName.trimmingCharacters(in: .whitespacesAndNewlines),
                onyxName.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }
}

#Preview { NicknameView() }
*/
