//
//  HomeInputRow.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Voice edit requested
extension Notification.Name {
    static let onyxVoiceEditRequested = Notification.Name("onyxVoiceEditRequested")
}

// MARK: - Input Row
// Now supports auto-conversation flow — once Onyx finishes speaking a
// reply to a VOICE-originated message, the mic reopens automatically
// so the exchange keeps flowing without needing to tap the button
// every single turn. Guarded carefully: only triggers after a genuine
// voice reply (not text), includes a silence timeout so an unanswered
// open mic doesn't sit there indefinitely, and stops the loop entirely
// if the user explicitly cancels a recording.
struct HomeInputRow: View {
    @ObservedObject var viewModel: ChatViewModel
    @StateObject private var voice = VoiceInputManager()

    @State private var isRecording = false
    @State private var silenceTimeoutTask: Task<Void, Never>?

    // How long an auto-opened mic waits for speech before giving up.
    // A manually-tapped recording has no such limit — only the
    // automatic, hands-free version needs this safety net.
    private let silenceTimeout: TimeInterval = 5.0

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            if isRecording {
                liveTranscriptBar
            } else {
                navigationBar
            }

            PTTButton(
                voice: voice,
                isRecording: $isRecording,
                onListeningChanged: { listening in
                    viewModel.setListening(listening)
                },
                onSend: { finalText in
                    viewModel.sendVoice(transcript: finalText)
                },
                onEditRequested: { transcript in
                    NotificationCenter.default.post(
                        name: .onyxVoiceEditRequested,
                        object: transcript
                    )
                },
                onCancelled: {
                    // User explicitly opted out — stop the auto-loop
                    // rather than silently staying primed to reopen the
                    // mic again on the next reply.
                    silenceTimeoutTask?.cancel()
                    viewModel.lastSendWasVoice = false
                }
            )
        }
        .onChange(of: voice.isRecording) { _, stillRecording in
            // FIXED — VoiceInputManager's interruption observer stops
            // the underlying engine correctly, but that only updates
            // voice.isRecording, not this view's own separate local
            // isRecording — the two were never actually linked. Without
            // this, an interruption left the view frozen showing the
            // stale transcript with no way to send it, since the view
            // still believed it was recording. This detects the
            // mismatch and resets local state to match reality.
            if !stillRecording && isRecording {
                isRecording = false
                viewModel.setListening(false)
                silenceTimeoutTask?.cancel()
            }
        }
        .onChange(of: viewModel.isSpeaking) { wasSpeaking, isSpeaking in
            // Onyx just finished talking (true -> false), the last
            // exchange was voice-originated, and nothing's already
            // recording — reopen the mic automatically.
            guard wasSpeaking, !isSpeaking, viewModel.lastSendWasVoice, !isRecording else { return }

            // Small delay so it doesn't feel like it's cutting him off
            // or racing the tail end of his own audio.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                autoStartRecording()
            }
        }
        .onChange(of: voice.transcript) { _, transcript in
            // Real speech detected — cancel the silence timeout so it
            // doesn't cut off someone who's genuinely mid-sentence.
            if !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                silenceTimeoutTask?.cancel()
            }
        }
    }

    // MARK: - Auto-restart
    private func autoStartRecording() {
        guard voice.permissionsGranted, !isRecording else { return }

        isRecording = true
        viewModel.setListening(true)
        voice.startRecording()

        // Safety net — if nothing's said within the timeout, quietly
        // cancel rather than leaving the mic open indefinitely.
        silenceTimeoutTask?.cancel()
        silenceTimeoutTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(silenceTimeout * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard isRecording,
                      voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { return }
                isRecording = false
                viewModel.setListening(false)
                voice.stopRecording(cancel: true)
                // Silence, not an explicit cancel — leave lastSendWasVoice
                // alone, since this isn't the user opting out, just a
                // quiet moment. The loop can still try again next reply.
            }
        }
    }

    // MARK: - Normal state — navigates to ChatView as before
    private var navigationBar: some View {
        NavigationLink(destination: ChatView(viewModel: viewModel)) {
            HStack(alignment: .center) {
                Text("type to text…")
                    .font(.system(size: 12.5, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxMuted)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 17)
            .background(Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 35)
                .stroke(Color.white.opacity(0.08), lineWidth: 2)
            )
            .cornerRadius(50)
            .opacity(0.7)
        }
    }

    // MARK: - Recording state
    // FIXED — .disabled(true) turned out to block ALL interaction with
    // the field, including the internal scroll gesture past the line
    // cap, not just editing. That's why growth/sizing looked right but
    // scrolling past 4 lines didn't work at all. Now uses a genuinely
    // enabled TextField (so scrolling works normally) bound to a local
    // state that's kept in sync with the live transcript — if anything
    // ever diverges from that (someone somehow typing into it, though
    // there's no real reason to during active recording), it snaps
    // back immediately, keeping it effectively non-editable without
    // disabling the control itself.
    @State private var displayedTranscript: String = ""

    // FIXED — removing .disabled(true) earlier (to restore scrolling,
    // which .disabled also blocked entirely) had a real side effect:
    // the field became genuinely focusable again, meaning tapping it
    // during listening/thinking/talking could bring up the keyboard.
    // This tracks focus and immediately rejects any attempt to gain
    // it — scrolling is a gesture-based interaction independent of
    // keyboard focus, so this blocks typing without affecting scroll.
    @FocusState private var transcriptFieldFocused: Bool

    private var liveTranscriptBar: some View {
        TextField(
            "",
            text: $displayedTranscript,
            prompt: Text("listening...")
                .font(.system(size: 12.5, weight: .light, design: .monospaced))
                .foregroundColor(Color.onyxMuted),
            axis: .vertical
        )
        .font(.system(size: 12.5, weight: .light, design: .monospaced))
        .foregroundColor(Color.onyxText)
        .lineLimit(1...4)
        .focused($transcriptFieldFocused)
        .onChange(of: transcriptFieldFocused) { _, focused in
            if focused { transcriptFieldFocused = false }
        }
        .onChange(of: voice.transcript) { _, newValue in
            displayedTranscript = newValue
        }
        .onChange(of: displayedTranscript) { _, newValue in
            // Snaps back if it ever diverges from the real transcript —
            // the only thing that should ever change this is voice
            // input itself, never direct typing.
            if newValue != voice.transcript {
                displayedTranscript = voice.transcript
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 17)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius: 24)
            .stroke(Color.white.opacity(0.08), lineWidth: 2)
        )
        .cornerRadius(24)
    }
}


/*
import SwiftUI

// MARK: - Voice edit requested
extension Notification.Name {
    static let onyxVoiceEditRequested = Notification.Name("onyxVoiceEditRequested")
}

// MARK: - Input Row
// Now supports auto-conversation flow — once Onyx finishes speaking a
// reply to a VOICE-originated message, the mic reopens automatically
// so the exchange keeps flowing without needing to tap the button
// every single turn. Guarded carefully: only triggers after a genuine
// voice reply (not text), includes a silence timeout so an unanswered
// open mic doesn't sit there indefinitely, and stops the loop entirely
// if the user explicitly cancels a recording.
struct HomeInputRow: View {
    @ObservedObject var viewModel: ChatViewModel
    @StateObject private var voice = VoiceInputManager()

    @State private var isRecording = false
    @State private var silenceTimeoutTask: Task<Void, Never>?

    // How long an auto-opened mic waits for speech before giving up.
    // A manually-tapped recording has no such limit — only the
    // automatic, hands-free version needs this safety net.
    private let silenceTimeout: TimeInterval = 5.0

    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            if isRecording {
                liveTranscriptBar
            } else {
                navigationBar
            }

            PTTButton(
                voice: voice,
                isRecording: $isRecording,
                onListeningChanged: { listening in
                    viewModel.setListening(listening)
                },
                onSend: { finalText in
                    viewModel.sendVoice(transcript: finalText)
                },
                onEditRequested: { transcript in
                    NotificationCenter.default.post(
                        name: .onyxVoiceEditRequested,
                        object: transcript
                    )
                },
                onCancelled: {
                    // User explicitly opted out — stop the auto-loop
                    // rather than silently staying primed to reopen the
                    // mic again on the next reply.
                    silenceTimeoutTask?.cancel()
                    viewModel.lastSendWasVoice = false
                }
            )
        }
        .onChange(of: viewModel.isSpeaking) { wasSpeaking, isSpeaking in
            // Onyx just finished talking (true -> false), the last
            // exchange was voice-originated, and nothing's already
            // recording — reopen the mic automatically.
            guard wasSpeaking, !isSpeaking, viewModel.lastSendWasVoice, !isRecording else { return }

            // Small delay so it doesn't feel like it's cutting him off
            // or racing the tail end of his own audio.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                autoStartRecording()
            }
        }
        .onChange(of: voice.transcript) { _, transcript in
            // Real speech detected — cancel the silence timeout so it
            // doesn't cut off someone who's genuinely mid-sentence.
            if !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                silenceTimeoutTask?.cancel()
            }
        }
    }

    // MARK: - Auto-restart
    private func autoStartRecording() {
        guard voice.permissionsGranted, !isRecording else { return }

        isRecording = true
        viewModel.setListening(true)
        voice.startRecording()

        // Safety net — if nothing's said within the timeout, quietly
        // cancel rather than leaving the mic open indefinitely.
        silenceTimeoutTask?.cancel()
        silenceTimeoutTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(silenceTimeout * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard isRecording,
                      voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { return }
                isRecording = false
                viewModel.setListening(false)
                voice.stopRecording(cancel: true)
                // Silence, not an explicit cancel — leave lastSendWasVoice
                // alone, since this isn't the user opting out, just a
                // quiet moment. The loop can still try again next reply.
            }
        }
    }

    // MARK: - Normal state — navigates to ChatView as before
    private var navigationBar: some View {
        NavigationLink(destination: ChatView(viewModel: viewModel)) {
            HStack(alignment: .center) {
                Text("type to text…")
                    .font(.system(size: 12.5, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxMuted)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 17)
            .background(Color.white.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 35)
                .stroke(Color.white.opacity(0.08), lineWidth: 2)
            )
            .cornerRadius(50)
            .opacity(0.7)
        }
    }

    // MARK: - Recording state
    private var liveTranscriptBar: some View {
        HStack(alignment: .center) {
            Text(voice.transcript.isEmpty ? "listening..." : voice.transcript)
                .font(.system(size: 12.5, weight: .light, design: .monospaced))
                .foregroundColor(voice.transcript.isEmpty ? Color.onyxMuted : Color.onyxText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 17)
        .background(Color.white.opacity(0.05))
        .overlay(RoundedRectangle(cornerRadius: 24)
            .stroke(Color.white.opacity(0.08), lineWidth: 2)
        )
        .cornerRadius(24)
    }
}
*/
