//
//  ChatView.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Chat View
struct ChatView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var settings: UserSettings
    @ObservedObject var viewModel: ChatViewModel
    @State private var inputText = ""
    @FocusState private var inputFocused: Bool

    @State private var showMemories = false
    @State private var showPinned = false
    @State private var pinBannerMessage: String?
    @State private var pinBannerToken: UUID?

    // True specifically when this ChatView session was opened via the
    // voice-edit flow (tapping the pencil button during recording),
    // NOT the normal navigation-link entry. Determines two things:
    // sending routes through sendVoice() instead of the plain text
    // send() (preserving Onyx's spoken reply even though the text was
    // manually corrected), and the view automatically dismisses back
    // to HomeView right after, so the user sees/hears the full
    // character-speaking experience rather than staring at ChatView's
    // text transcript for a reply that was really meant to be heard.
    @State private var cameFromVoiceEdit = false

    // One enum tracking which destructive action (if any) is pending
    // confirmation — a single alert with dynamic wording per case,
    // rather than three separate Bool flags and three separate alerts.
    private enum PendingClearAction: Identifiable {
        case chat, memory, both
        var id: Self { self }

        var title: String {
            switch self {
            case .chat:   return "Clear chat?"
            case .memory: return "Clear memory?"
            case .both:   return "Clear chat and memory?"
            }
        }

        var message: String {
            switch self {
            case .chat:   return "This permanently deletes your entire conversation history. This can't be undone."
            case .memory: return "This permanently deletes everything Onyx remembers about you. This can't be undone."
            case .both:   return "This permanently deletes your entire conversation history and everything Onyx remembers about you. This can't be undone."
            }
        }
    }

    @State private var pendingClearAction: PendingClearAction?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                ChatNavBar(
                    dismiss: dismiss,
                    onMemoriesTap: {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                            showMemories = true
                        }
                    },
                    onPinnedTap: {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                            showPinned = true
                        }
                    },
                    onClearChat:   { pendingClearAction = .chat },
                    onClearMemory: { pendingClearAction = .memory },
                    onClearBoth:   { pendingClearAction = .both }
                )

                MessageList(viewModel: viewModel)
                    .padding(.top, 12)

                ChatInputBar(text: $inputText, onSend: {
                    let textToSend = inputText
                    inputText = ""

                    if cameFromVoiceEdit {
                        cameFromVoiceEdit = false
                        viewModel.sendVoice(transcript: textToSend)
                        // Return to HomeView right after sending, so the
                        // user sees Onyx actually speak the reply on the
                        // character stage, rather than staying on
                        // ChatView's text transcript for a reply that
                        // was really meant to be heard.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            dismiss()
                        }
                    } else {
                        viewModel.send(text: textToSend)
                    }
                }, isFocused: $inputFocused)
                .padding(.bottom, 12)
            }

            if showMemories {
                MemoriesCard(onDismiss: { showMemories = false })
                    .zIndex(1000)
            }

            if showPinned {
                PinnedMessagesCard(viewModel: viewModel, onDismiss: { showPinned = false })
                    .zIndex(1000)
            }

            if let message = pinBannerMessage {
                TopBanner(text: message)
                    .padding(.top, 85)
                    .transition(
                        .asymmetric(
                            insertion: .move(edge: .top).combined(with: .opacity),
                            removal: .opacity
                        )
                    )
                    .zIndex(1001)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationBarHidden(true)
        .preferredColorScheme(.dark)
        .swipeBackEnabled()
        .onAppear {
            if let transcript = viewModel.pendingVoiceTranscript {
                inputText = transcript
                cameFromVoiceEdit = true
                viewModel.pendingVoiceTranscript = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    inputFocused = true
                }
            }
        }
        .onChange(of: viewModel.pinLimitBannerMessage) { _, message in
            guard let message else { return }
            let token = UUID()
            pinBannerToken = token

            withAnimation(.spring(response: 0.4, dampingFraction: 0.8, blendDuration: 0)) {
                pinBannerMessage = message
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                guard pinBannerToken == token else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    pinBannerMessage = nil
                }
            }
            viewModel.pinLimitBannerMessage = nil
        }
        .alert(
            pendingClearAction?.title ?? "",
            isPresented: Binding(
                get: { pendingClearAction != nil },
                set: { if !$0 { pendingClearAction = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) { pendingClearAction = nil }
            Button("Delete", role: .destructive) {
                guard let action = pendingClearAction else { return }
                Task {
                    switch action {
                    case .chat:   await viewModel.clearChatOnly()
                    case .memory: await viewModel.clearMemoryOnly()
                    case .both:   await viewModel.clearConversationAndMemory()
                    }
                }
                pendingClearAction = nil
            }
        } message: {
            Text(pendingClearAction?.message ?? "")
        }
    }
}

#Preview {
    ChatView(viewModel: ChatViewModel())
        .environmentObject(UserSettings())
}

/*
import SwiftUI

// MARK: - Chat View
struct ChatView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var settings: UserSettings
    @ObservedObject var viewModel: ChatViewModel
    @State private var inputText = ""
    @FocusState private var inputFocused: Bool

    @State private var showMemories = false

    // True specifically when this ChatView session was opened via the
    // voice-edit flow (tapping the pencil button during recording),
    // NOT the normal navigation-link entry. Determines two things:
    // sending routes through sendVoice() instead of the plain text
    // send() (preserving Onyx's spoken reply even though the text was
    // manually corrected), and the view automatically dismisses back
    // to HomeView right after, so the user sees/hears the full
    // character-speaking experience rather than staring at ChatView's
    // text transcript for a reply that was really meant to be heard.
    @State private var cameFromVoiceEdit = false

    // One enum tracking which destructive action (if any) is pending
    // confirmation — a single alert with dynamic wording per case,
    // rather than three separate Bool flags and three separate alerts.
    private enum PendingClearAction: Identifiable {
        case chat, memory, both
        var id: Self { self }

        var title: String {
            switch self {
            case .chat:   return "Clear chat?"
            case .memory: return "Clear memory?"
            case .both:   return "Clear chat and memory?"
            }
        }

        var message: String {
            switch self {
            case .chat:   return "This permanently deletes your entire conversation history. This can't be undone."
            case .memory: return "This permanently deletes everything Onyx remembers about you. This can't be undone."
            case .both:   return "This permanently deletes your entire conversation history and everything Onyx remembers about you. This can't be undone."
            }
        }
    }

    @State private var pendingClearAction: PendingClearAction?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                ChatNavBar(
                    dismiss: dismiss,
                    onMemoriesTap: {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                            showMemories = true
                        }
                    },
                    onClearChat:   { pendingClearAction = .chat },
                    onClearMemory: { pendingClearAction = .memory },
                    onClearBoth:   { pendingClearAction = .both }
                )

                MessageList(viewModel: viewModel)
                    .padding(.top, 12)

                ChatInputBar(text: $inputText, onSend: {
                    let textToSend = inputText
                    inputText = ""

                    if cameFromVoiceEdit {
                        cameFromVoiceEdit = false
                        viewModel.sendVoice(transcript: textToSend)
                        // Return to HomeView right after sending, so the
                        // user sees Onyx actually speak the reply on the
                        // character stage, rather than staying on
                        // ChatView's text transcript for a reply that
                        // was really meant to be heard.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            dismiss()
                        }
                    } else {
                        viewModel.send(text: textToSend)
                    }
                }, isFocused: $inputFocused)
                .padding(.bottom, 12)
            }

            if showMemories {
                MemoriesCard(onDismiss: { showMemories = false })
                    .zIndex(1000)
            }
        }
        .navigationBarHidden(true)
        .preferredColorScheme(.dark)
        .swipeBackEnabled()
        .onAppear {
            if let transcript = viewModel.pendingVoiceTranscript {
                inputText = transcript
                cameFromVoiceEdit = true
                viewModel.pendingVoiceTranscript = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    inputFocused = true
                }
            }
        }
        .alert(
            pendingClearAction?.title ?? "",
            isPresented: Binding(
                get: { pendingClearAction != nil },
                set: { if !$0 { pendingClearAction = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) { pendingClearAction = nil }
            Button("Delete", role: .destructive) {
                guard let action = pendingClearAction else { return }
                Task {
                    switch action {
                    case .chat:   await viewModel.clearChatOnly()
                    case .memory: await viewModel.clearMemoryOnly()
                    case .both:   await viewModel.clearConversationAndMemory()
                    }
                }
                pendingClearAction = nil
            }
        } message: {
            Text(pendingClearAction?.message ?? "")
        }
    }
}

#Preview {
    ChatView(viewModel: ChatViewModel())
        .environmentObject(UserSettings())
}
*/

/*
import SwiftUI

// MARK: - Chat View
struct ChatView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var settings: UserSettings
    @ObservedObject var viewModel: ChatViewModel
    @State private var inputText = ""
    @FocusState private var inputFocused: Bool

    @State private var showMemories = false

    // One enum tracking which destructive action (if any) is pending
    // confirmation — a single alert with dynamic wording per case,
    // rather than three separate Bool flags and three separate alerts.
    private enum PendingClearAction: Identifiable {
        case chat, memory, both
        var id: Self { self }

        var title: String {
            switch self {
            case .chat:   return "Clear chat?"
            case .memory: return "Clear memory?"
            case .both:   return "Clear chat and memory?"
            }
        }

        var message: String {
            switch self {
            case .chat:   return "This permanently deletes your entire conversation history. This can't be undone."
            case .memory: return "This permanently deletes everything Onyx remembers about you. This can't be undone."
            case .both:   return "This permanently deletes your entire conversation history and everything Onyx remembers about you. This can't be undone."
            }
        }
    }

    @State private var pendingClearAction: PendingClearAction?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                ChatNavBar(
                    dismiss: dismiss,
                    onMemoriesTap: {
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                            showMemories = true
                        }
                    },
                    onClearChat:   { pendingClearAction = .chat },
                    onClearMemory: { pendingClearAction = .memory },
                    onClearBoth:   { pendingClearAction = .both }
                )

                MessageList(viewModel: viewModel)
                    .padding(.top, 12)

                ChatInputBar(text: $inputText, onSend: {
                    viewModel.send(text: inputText)
                    inputText = ""
                }, isFocused: $inputFocused)
                .padding(.bottom, 12)
            }

            if showMemories {
                MemoriesCard(onDismiss: { showMemories = false })
                    .zIndex(1000)
            }
        }
        .navigationBarHidden(true)
        .preferredColorScheme(.dark)
        .swipeBackEnabled()
        .alert(
            pendingClearAction?.title ?? "",
            isPresented: Binding(
                get: { pendingClearAction != nil },
                set: { if !$0 { pendingClearAction = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) { pendingClearAction = nil }
            Button("Delete", role: .destructive) {
                guard let action = pendingClearAction else { return }
                Task {
                    switch action {
                    case .chat:   await viewModel.clearChatOnly()
                    case .memory: await viewModel.clearMemoryOnly()
                    case .both:   await viewModel.clearConversationAndMemory()
                    }
                }
                pendingClearAction = nil
            }
        } message: {
            Text(pendingClearAction?.message ?? "")
        }
    }
}

#Preview {
    ChatView(viewModel: ChatViewModel())
        .environmentObject(UserSettings())
}
*/
