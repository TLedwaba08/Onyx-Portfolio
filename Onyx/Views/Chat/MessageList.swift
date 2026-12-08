//
//  MessageList.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI
import FirebaseCore

// MARK: - Message List
struct MessageList: View {
    @ObservedObject var viewModel: ChatViewModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Shown only for a genuinely first-time user (never
                // sent a message, ever — not just "chat is currently
                // empty," which could also mean someone just cleared
                // an existing conversation via the new clear-chat
                // feature). Replaces the otherwise-blank scroll area
                // with a few tappable starter prompts.
                if viewModel.messages.isEmpty && !viewModel.hasSentFirstMessage {
                    SuggestedQuestionsView(viewModel: viewModel)
                        .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(viewModel.messages.enumerated()), id: \.element.id) { index, msg in
                            if shouldShowDateSeparator(at: index) {
                                DateSeparator(date: msg.createdAt.dateValue())
                                    .padding(.vertical, 6)
                            }

                            MessageBubble(
                                message: msg,
                                onDelete: { viewModel.deleteMessage(msg) },
                                onTogglePin: { viewModel.togglePin(msg) }
                            )
                            .id(msg.id)
                        }

                        if viewModel.isLoading {
                            TypingIndicatorBubble()
                                .id("typingIndicator")
                                .transition(.opacity)
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 20)
            .onChange(of: viewModel.messages.count) {
                if let last = viewModel.messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            .onChange(of: viewModel.isLoading) { _, loading in
                if loading {
                    withAnimation { proxy.scrollTo("typingIndicator", anchor: .bottom) }
                }
            }
            .onAppear {
                if let last = viewModel.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }
    
    private func shouldShowDateSeparator(at index: Int) -> Bool {
        let messages = viewModel.messages
        guard index < messages.count else { return false }

        let current = messages[index].createdAt.dateValue()

        if index == 0 {
            return true
        }

        let previous = messages[index - 1].createdAt.dateValue()
        return !Calendar.current.isDate(current, inSameDayAs: previous)
    }
}

// MARK: - Suggested Questions (first-time users only)
private struct SuggestedQuestionsView: View {
    @ObservedObject var viewModel: ChatViewModel

    // Chosen to give a genuine taste of Onyx's actual range in one
    // tap each — personality/attitude, a direct character question,
    // something open-ended, and something that invites him to just
    // talk rather than needing a specific answer.
    private let suggestions = [
        "so what's your deal",
        "convince me to keep talking to you",
        "what can you actually help with",
        "just say something",
    ]

    var body: some View {
        VStack(spacing: 10) {
            Text("not sure what to say? try one of these")
                .font(.system(size: 10, weight: .light, design: .monospaced))
                .kerning(1)
                .foregroundColor(Color.onyxMuted)
                .padding(.bottom, 6)

            ForEach(suggestions, id: \.self) { suggestion in
                Button {
                    viewModel.send(text: suggestion)
                } label: {
                    Text(suggestion)
                        .font(.system(size: 12, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.65))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }
}

// MARK: - Date Separator
private struct DateSeparator: View {
    let date: Date

    private var label: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "today"
        } else if calendar.isDateInYesterday(date) {
            return "yesterday"
        } else {
            let formatter = DateFormatter()
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
            formatter.dateFormat = sameYear ? "MMM d" : "MMM d, yyyy"
            return formatter.string(from: date).lowercased()
        }
    }

    var body: some View {
        HStack {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)

            Text(label)
                .font(.system(size: 10, weight: .light, design: .monospaced))
                .kerning(1.5)
                .foregroundColor(Color.white.opacity(0.25))
                .padding(.horizontal, 10)
                .fixedSize()

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
        }
    }
}

/*
import SwiftUI
import FirebaseCore

// MARK: - Message List
struct MessageList: View {
    @ObservedObject var viewModel: ChatViewModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Shown only for a genuinely first-time user (never
                // sent a message, ever — not just "chat is currently
                // empty," which could also mean someone just cleared
                // an existing conversation via the new clear-chat
                // feature). Replaces the otherwise-blank scroll area
                // with a few tappable starter prompts.
                if viewModel.messages.isEmpty && !viewModel.hasSentFirstMessage {
                    SuggestedQuestionsView(viewModel: viewModel)
                        .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(viewModel.messages.enumerated()), id: \.element.id) { index, msg in
                            if shouldShowDateSeparator(at: index) {
                                DateSeparator(date: msg.createdAt.dateValue())
                                    .padding(.vertical, 6)
                            }

                            MessageBubble(
                                message: msg,
                                onDelete: { viewModel.deleteMessage(msg) }
                            )
                            .id(msg.id)
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 20)
            .onChange(of: viewModel.messages.count) {
                if let last = viewModel.messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            .onAppear {
                if let last = viewModel.messages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
    }

    private func shouldShowDateSeparator(at index: Int) -> Bool {
        let messages = viewModel.messages
        guard index < messages.count else { return false }

        let current = messages[index].createdAt.dateValue()

        if index == 0 {
            return true
        }

        let previous = messages[index - 1].createdAt.dateValue()
        return !Calendar.current.isDate(current, inSameDayAs: previous)
    }
}

// MARK: - Suggested Questions (first-time users only)
private struct SuggestedQuestionsView: View {
    @ObservedObject var viewModel: ChatViewModel

    // Chosen to give a genuine taste of Onyx's actual range in one
    // tap each — personality/attitude, a direct character question,
    // something open-ended, and something that invites him to just
    // talk rather than needing a specific answer.
    private let suggestions = [
        "so what's your deal",
        "convince me to keep talking to you",
        "what can you actually help with",
        "just say something",
    ]

    var body: some View {
        VStack(spacing: 10) {
            Text("not sure what to say? try one of these")
                .font(.system(size: 10, weight: .light, design: .monospaced))
                .kerning(1)
                .foregroundColor(Color.onyxMuted)
                .padding(.bottom, 6)

            ForEach(suggestions, id: \.self) { suggestion in
                Button {
                    viewModel.send(text: suggestion)
                } label: {
                    Text(suggestion)
                        .font(.system(size: 12, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.65))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color.white.opacity(0.05))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(Color.white.opacity(0.08), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }
}

// MARK: - Date Separator
private struct DateSeparator: View {
    let date: Date

    private var label: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "today"
        } else if calendar.isDateInYesterday(date) {
            return "yesterday"
        } else {
            let formatter = DateFormatter()
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: Date())
            formatter.dateFormat = sameYear ? "MMM d" : "MMM d, yyyy"
            return formatter.string(from: date).lowercased()
        }
    }

    var body: some View {
        HStack {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)

            Text(label)
                .font(.system(size: 10, weight: .light, design: .monospaced))
                .kerning(1.5)
                .foregroundColor(Color.white.opacity(0.25))
                .padding(.horizontal, 10)
                .fixedSize()

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 1)
        }
    }
}
*/
