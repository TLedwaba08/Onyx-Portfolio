//
//  MessageBubble.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Message Bubble
struct MessageBubble: View {
    let message: ChatMessage
    var onDelete: () -> Void = {}
    var onTogglePin: () -> Void = {}

    var body: some View {
        HStack {
            if message.isUser { Spacer(minLength: 60) }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                Text(message.text)
                    .font(.system(size: 12.5, weight: .light, design: .monospaced))
                    .lineSpacing(4)
                    .foregroundColor(Color.onyxText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(message.isUser ? Color.white.opacity(0.08) : Color.white.opacity(0.05))
                    .clipShape(
                        RoundedRectangle(cornerRadius: 18)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        .clear,
                                        .white.opacity(0.25),
                                        .clear
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                lineWidth: 1
                            )
                            .blur(radius: 0.6)
                    )
                    // Native long-press context menu — automatically
                    // handles the gesture and presents a system-style
                    // menu, the same interaction pattern as iMessage's
                    // own bubble long-press, rather than a custom
                    // gesture recognizer built from scratch. No
                    // confirmation dialog here deliberately — a single
                    // message is low-stakes and bounded, unlike the
                    // full-history clear actions, matching standard
                    // messaging-app convention.
                    .contextMenu {
                        Button {
                            onTogglePin()
                        } label: {
                            Label(
                                message.isPinned ? "Unpin" : "Pin",
                                systemImage: message.isPinned ? "pin.slash" : "pin"
                            )
                        }
                        Button(role: .destructive) {
                            onDelete()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }

                HStack(spacing: 4) {
                    if message.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 8))
                            .foregroundColor(Color.onyxMuted)
                    }
                    Text(message.time)
                        .font(.system(size: 9, weight: .light, design: .monospaced))
                        .kerning(1)
                        .foregroundColor(Color.onyxMuted)
                }
                .padding(.horizontal, 4)
            }
            .padding(.vertical, 2)
            
            if !message.isUser { Spacer(minLength: 60) }
        }
    }
}

// MARK: - Typing Indicator Bubble
// Shown in MessageList in place of Onyx's reply while one is in
// flight. Deliberately styled identically to a real non-user bubble
// (same background, same gradient stroke) so it reads as "he's about
// to say something right here," rather than a generic loading spinner
// that could be mistaken for an app-wide loading state.
struct TypingIndicatorBubble: View {
    @State private var animate = false

    var body: some View {
        HStack {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(Color.onyxText.opacity(0.5))
                        .frame(width: 6, height: 6)
                        .offset(y: animate ? -4 : 0)
                        .animation(
                            .easeInOut(duration: 0.5)
                                .repeatForever(autoreverses: true)
                                .delay(Double(i) * 0.15),
                            value: animate
                        )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.white.opacity(0.05))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(
                        LinearGradient(
                            colors: [.clear, .white.opacity(0.25), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1
                    )
                    .blur(radius: 0.6)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .onAppear { animate = true }

            Spacer(minLength: 60)
        }
        .padding(.vertical, 2)
    }
}

/*
import SwiftUI

// MARK: - Message Bubble
struct MessageBubble: View {
    let message: ChatMessage
    var onDelete: () -> Void = {}

    var body: some View {
        HStack {
            if message.isUser { Spacer(minLength: 60) }
            VStack(alignment: message.isUser ? .trailing : .leading, spacing: 4) {
                Text(message.text)
                    .font(.system(size: 12.5, weight: .light, design: .monospaced))
                    .lineSpacing(4)
                    .foregroundColor(Color.onyxText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(message.isUser ? Color.white.opacity(0.08) : Color.white.opacity(0.05))
                    .clipShape(
                        RoundedRectangle(cornerRadius: 18)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        .clear,
                                        .white.opacity(0.25),
                                        .clear
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                lineWidth: 1
                            )
                            .blur(radius: 0.6)
                    )
                    // Native long-press context menu — automatically
                    // handles the gesture and presents a system-style
                    // menu, the same interaction pattern as iMessage's
                    // own bubble long-press, rather than a custom
                    // gesture recognizer built from scratch. No
                    // confirmation dialog here deliberately — a single
                    // message is low-stakes and bounded, unlike the
                    // full-history clear actions, matching standard
                    // messaging-app convention.
                    .contextMenu {
                        Button(role: .destructive) {
                            onDelete()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }

                Text(message.time)
                    .font(.system(size: 9, weight: .light, design: .monospaced))
                    .kerning(1)
                    .foregroundColor(Color.onyxMuted)
                    .padding(.horizontal, 4)
            }
            .padding(.vertical, 2)
            
            if !message.isUser { Spacer(minLength: 60) }
        }
    }
}
*/
