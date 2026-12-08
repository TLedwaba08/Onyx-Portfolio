//
//  MemoriesIntroView.swift
//  Onyx
//
//  Created on 2026/07/30.
//

import SwiftUI

struct MemoriesIntroView: View {
    var onComplete: () -> Void = {}
    var stepLabel: String = "3 of 3"
    var uid: String? = nil

    @State private var visible = false
    @State private var noteText = ""
    @State private var isSaving = false
    @FocusState private var fieldFocused: Bool

    private let service = MemoriesService()

    private var trimmedNote: String {
        noteText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            Color.onyxBG.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                VStack(alignment: .leading, spacing: 0) {

                    Text(stepLabel)
                        .font(.system(size: 9, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.18))
                        .padding(.bottom, 28)

                    Text("i remember things")
                        .font(.system(size: 22, weight: .light, design: .monospaced))
                        .kerning(1.5)
                        .foregroundColor(Color.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 12)

                    Text("not just the last thing you said. patterns, things you mention more than once, stuff you meant to follow through on. give me one thing to start with, or skip it.")
                        .font(.system(size: 14, weight: .light, design: .monospaced))
                        .kerning(0.5)
                        .foregroundColor(Color.onyxMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(5)
                        .padding(.bottom, 28)

                    TextField(
                        "",
                        text: $noteText,
                        prompt: Text("something worth remembering...")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted),
                        axis: .vertical
                    )
                    .font(.system(size: 13, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxText)
                    .lineLimit(1...3)
                    .focused($fieldFocused)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.05))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.08), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.bottom, 32)

                    // Same compact capsule as every other onboarding
                    // screen. Label doubles as the skip affordance —
                    // empty input just continues, no separate "skip"
                    // control needed.
                    Button(action: continueTapped) {
                        HStack(spacing: 8) {
                            if isSaving {
                                ProgressView()
                                    .tint(Color.white.opacity(0.7))
                                    .scaleEffect(0.7)
                            } else {
                                Text(trimmedNote.isEmpty ? "got it" : "remember this")
                                    .font(.system(size: 13, weight: .light, design: .monospaced))
                                    .kerning(2)
                                    .foregroundColor(Color.white.opacity(0.7))
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 12, weight: .light))
                                    .foregroundColor(Color.white.opacity(0.7))
                            }
                        }
                        .padding(.horizontal, 22)
                        .frame(height: 44)
                        .background(Color.white.opacity(0.05))
                        .clipShape(Capsule())
                    }
                    .disabled(isSaving)
                }
                .padding(.horizontal, 32)

                Spacer()
            }
            .opacity(visible ? 1 : 0)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.5).delay(0.15)) { visible = true }
        }
    }

    private func continueTapped() {
        fieldFocused = false

        guard !trimmedNote.isEmpty, let uid else {
            onComplete()
            return
        }

        isSaving = true
        Task {
            await service.addMemory(content: trimmedNote, uid: uid)
            isSaving = false
            onComplete()
        }
    }
}

#Preview { MemoriesIntroView() }

/*
import SwiftUI

struct MemoriesIntroView: View {
    var onComplete: () -> Void = {}
    var stepLabel: String = "4 of 4"

    @State private var visible = false

    var body: some View {
        ZStack {
            Color.onyxBG.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                VStack(alignment: .leading, spacing: 0) {

                    Text(stepLabel)
                        .font(.system(size: 9, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.18))
                        .padding(.bottom, 28)

                    Text("i remember things")
                        .font(.system(size: 22, weight: .light, design: .monospaced))
                        .kerning(1.5)
                        .foregroundColor(Color.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 12)

                    Text("not just the last thing you said. patterns, things you mention more than once, stuff you meant to follow through on. you can see all of it, and remove anything, anytime.")
                        .font(.system(size: 14, weight: .light, design: .monospaced))
                        .kerning(0.5)
                        .foregroundColor(Color.onyxMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(5)
                        .padding(.bottom, 52)

                    // Compact capsule button — same visual language as
                    // AuthButton (background fill, capsule shape) without
                    // reusing the shared component directly, matching
                    // the treatment applied to NicknameView's button.
                    Button(action: onComplete) {
                        HStack(spacing: 8) {
                            Text("got it")
                                .font(.system(size: 13, weight: .light, design: .monospaced))
                                .kerning(2.5)
                                .foregroundColor(Color.white.opacity(0.7))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 12, weight: .light))
                                .foregroundColor(Color.white.opacity(0.7))
                        }
                        .padding(.horizontal, 22)
                        .frame(height: 44)
                        .background(Color.white.opacity(0.05))
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 32)

                Spacer()
            }
            .opacity(visible ? 1 : 0)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.5).delay(0.15)) { visible = true }
        }
    }
}

#Preview { MemoriesIntroView() }
*/
