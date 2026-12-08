//
//  ChatInputBar.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Chat Input Bar
struct ChatInputBar: View {
    @Binding var text: String
    var onSend: () -> Void = {}
    var isFocused: FocusState<Bool>.Binding

    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            // axis: .vertical + a line range is what actually enables
            // WhatsApp-style auto-growing behavior — the field expands
            // as text wraps, up to the cap, rather than clipping a long
            // single-line string. Previously this had no axis set,
            // which defaults to single-line-only, clipping instead of
            // growing regardless of how long the typed text got.
            TextField(
                "",
                text: $text,
                prompt: Text("say something…")
                    .font(.system(size: 12, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxMuted),
                axis: .vertical
            )
            .font(.system(size: 12, weight: .light, design: .monospaced))
            .foregroundColor(Color.onyxText)
            .lineLimit(1...6)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .cornerRadius(20)
            .submitLabel(.send)
            .onSubmit { sendMessage() }
            .focused(isFocused)

            if hasText {
                Button(action: sendMessage) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.1))
                            .overlay(
                                Circle().stroke(Color.white.opacity(0.18), lineWidth: 1)
                            )
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13, weight: .light))
                            .foregroundColor(Color.white.opacity(0.75))
                    }
                    .frame(width: 40, height: 40)
                }
                .transition(.scale(scale: 0.7).combined(with: .opacity))
                // Keeps the send button pinned to the bottom of the
                // growing input, matching where the last line of text
                // sits, rather than centering against the whole
                // (potentially multi-line) field height.
                .padding(.bottom, 2)
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: hasText)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(
            LinearGradient(
                colors: [Color.black, Color.black.opacity(0)],
                startPoint: .bottom, endPoint: .top)
        )
    }

    private func sendMessage() {
        guard hasText else { return }
        onSend()
    }
}

/*
import SwiftUI

// MARK: - Chat Input Bar
struct ChatInputBar: View {
    @Binding var text: String
    var onSend: () -> Void = {}
    var isFocused: FocusState<Bool>.Binding

    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        HStack(spacing: 10) {
            TextField("", text: $text, prompt:
                Text("say something…")
                    .font(.system(size: 12, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxMuted)
            )
            .font(.system(size: 12, weight: .light, design: .monospaced))
            .foregroundColor(Color.onyxText)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .cornerRadius(24)
            .submitLabel(.send)
            .onSubmit { sendMessage() }
            .focused(isFocused)

            if hasText {
                Button(action: sendMessage) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.1))
                            .overlay(
                                Circle().stroke(Color.white.opacity(0.18), lineWidth: 1)
                            )
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13, weight: .light))
                            .foregroundColor(Color.white.opacity(0.75))
                    }
                    .frame(width: 40, height: 40)
                }
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: hasText)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(
            LinearGradient(
                colors: [Color.black, Color.black.opacity(0)],
                startPoint: .bottom, endPoint: .top)
        )
    }

    private func sendMessage() {
        guard hasText else { return }
        onSend()
    }
}
*/
