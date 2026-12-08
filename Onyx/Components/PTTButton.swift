//
//  PTTButton.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - PTT Button (tap to talk, tap again to send)
// SIMPLIFIED — editing no longer happens in place here (that caused a
// real problem: the keyboard covering half the screen and hiding the
// bar entirely). Editing now hands off to ChatView instead, which
// already handles keyboard avoidance correctly. This button only needs
// two states again: idle and recording.
struct PTTButton: View {

    @ObservedObject var voice: VoiceInputManager
    @Binding var isRecording: Bool

    var onListeningChanged: (Bool) -> Void
    var onSend: (String) -> Void
    /// Called when the edit button is tapped — hands the current
    /// transcript up to HomeInputRow, which navigates to ChatView with
    /// it pre-filled, rather than switching into an in-place edit mode.
    var onEditRequested: (String) -> Void
    /// Called when the user explicitly cancels a recording — signals
    /// "I'm done with voice for now," used to break out of the
    /// auto-conversation loop rather than silently staying primed to
    /// reopen the mic again next time.
    var onCancelled: () -> Void = {}

    @State private var permissionDenied = false

    // Single shared trigger for both cancel and edit — they orbit in
    // and back out together, as one coordinated pair.
    @State private var topButtonsVisible = false

    var body: some View {
        ZStack {
            if isRecording {
                Button {
                    cancelRecording()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.08))
                            .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.6))
                    }
                    .frame(width: 44, height: 44)
                }
                .offset(
                    x: topButtonsVisible ? -26 : 170,
                    y: topButtonsVisible ? -78 : 4
                )
                .opacity(topButtonsVisible ? 1 : 0)
                .animation(.spring(response: 0.45, dampingFraction: 0.73), value: topButtonsVisible)

                Button {
                    requestEdit()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.1))
                            .overlay(Circle().stroke(Color.white.opacity(0.2), lineWidth: 1))
                        Image(systemName: "pencil")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.7))
                    }
                    .frame(width: 44, height: 44)
                }
                .offset(
                    x: topButtonsVisible ? 26 : 170,
                    y: topButtonsVisible ? -78 : 4
                )
                .opacity(topButtonsVisible ? 1 : 0)
                .animation(.spring(response: 0.45, dampingFraction: 0.73), value: topButtonsVisible)
            }

            if isRecording {
                Circle()
                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
                    .frame(width: 92, height: 92)
                Circle()
                    .stroke(Color.white.opacity(0.03), lineWidth: 1)
                    .frame(width: 112, height: 112)
            }

            Button {
                if isRecording {
                    finishAndSend()
                } else {
                    startRecording()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(isRecording ? 0.13 : 0.07))
                        .overlay(Circle().stroke(Color.white.opacity(isRecording ? 0.5 : 0.18), lineWidth: 1.5))
                        .frame(width: 72, height: 72)
                        .shadow(color: .white.opacity(isRecording ? 0.08 : 0), radius: 12)

                    VStack(alignment: .center, spacing: 4) {
                        Image(systemName: isRecording ? "arrow.up" : "mic")
                            .font(.system(size: 18, weight: isRecording ? .semibold : .ultraLight))
                            .foregroundColor(Color.white.opacity(isRecording ? 1 : 0.5))
                        Text(isRecording ? "send" : "tap")
                            .font(.system(size: 9, weight: .light, design: .monospaced))
                            .kerning(isRecording ? 1 : 2.5)
                            .foregroundColor(Color.white.opacity(isRecording ? 1 : 0.3))
                    }
                }
            }
            .frame(width: 112, height: 112, alignment: .center)
            .scaleEffect(isRecording ? 0.96 : 1.2)
            .animation(.easeInOut(duration: 0.12), value: isRecording)
        }
        .onAppear {
            voice.requestPermissions { _ in }
        }
        .onChange(of: isRecording) { _, recording in
            // FIXED — previously the false branch set this instantly
            // with no animation, causing the buttons to snap away
            // rather than exit symmetrically to how they arrived.
            // Wrapped in withAnimation now for both directions.
            if recording {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.73)) {
                        topButtonsVisible = true
                    }
                }
            } else {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.73)) {
                    topButtonsVisible = false
                }
            }
        }
        .alert("Microphone access needed", isPresented: $permissionDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Onyx needs microphone and speech recognition access to hear you.")
        }
    }

    // MARK: - Actions

    private func startRecording() {
        if voice.permissionsGranted {
            beginRecordingUI()
        } else {
            voice.requestPermissions { granted in
                if granted {
                    beginRecordingUI()
                } else {
                    permissionDenied = true
                }
            }
        }
    }

    private func beginRecordingUI() {
        isRecording = true
        onListeningChanged(true)
        voice.startRecording()
    }

    private func finishAndSend() {
        isRecording = false
        onListeningChanged(false)
        voice.stopRecording()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let finalText = voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if finalText.isEmpty {
                NotificationCenter.default.post(
                    name: .voiceError,
                    object: "Didn't catch that"
                )
            } else {
                onSend(finalText)
            }
        }
    }

    /// Stops recording and hands the transcript off for editing
    /// elsewhere (ChatView), rather than switching into an in-place
    /// text field here — the earlier in-place approach caused the
    /// keyboard to cover the bar and hide the transcript entirely.
    private func requestEdit() {
        isRecording = false
        onListeningChanged(false)
        voice.stopRecording()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let text = voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            onEditRequested(text)
        }
    }

    private func cancelRecording() {
        isRecording = false
        onListeningChanged(false)
        voice.stopRecording(cancel: true)
        onCancelled()
    }
}

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()
        PTTButton(
            voice: VoiceInputManager(),
            isRecording: .constant(false),
            onListeningChanged: { _ in },
            onSend: { _ in },
            onEditRequested: { _ in }
        )
    }
}

/*
import SwiftUI

// MARK: - PTT Button (tap to talk, tap again to send)
struct PTTButton: View {

    var onListeningChanged: (Bool) -> Void
    var onFinishedRecording: (String) -> Void

    @StateObject private var voice = VoiceInputManager()
    @State private var isRecording = false
    @State private var permissionDenied = false

    // Drives the cancel button's entrance — starts off-screen to the
    // right and slides to sit directly above the main button once
    // recording starts, per the "revolve in from off-screen" spec.
    @State private var cancelButtonVisible = false

    var body: some View {
        ZStack {
            // Cancel button — only exists while recording. Positioned
            // above the main button, slides in from the right.
            if isRecording {
                Button {
                    cancelRecording()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.08))
                            .overlay(Circle().stroke(Color.white.opacity(0.15), lineWidth: 1))
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.6))
                    }
                    .frame(width: 44, height: 44)
                }
                .offset(y: -78)
                .offset(x: cancelButtonVisible ? 0 : 140)
                .opacity(cancelButtonVisible ? 1 : 0)
                .animation(.spring(response: 0.4, dampingFraction: 0.75), value: cancelButtonVisible)
            }

            // Ambient rings while recording
            if isRecording {
                Circle()
                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
                    .frame(width: 92, height: 92)
                Circle()
                    .stroke(Color.white.opacity(0.03), lineWidth: 1)
                    .frame(width: 112, height: 112)
            }

            // Main button — tap to talk, tap again to send
            Button {
                if isRecording {
                    finishAndSend()
                } else {
                    startRecording()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(isRecording ? 0.13 : 0.07))
                        .overlay(Circle().stroke(Color.white.opacity(isRecording ? 0.5 : 0.18), lineWidth: 1.5))
                        .frame(width: 72, height: 72)
                        .shadow(color: .white.opacity(isRecording ? 0.08 : 0), radius: 12)

                    VStack(alignment: .center, spacing: 4) {
                        Image(systemName: isRecording ? "arrow.up" : "mic")
                            .font(.system(size: 18, weight: isRecording ? .semibold : .ultraLight))
                            .foregroundColor(Color.white.opacity(isRecording ? 1 : 0.5))
                        Text(isRecording ? "send" : "tap")
                            .font(.system(size: 9, weight: .light, design: .monospaced))
                            .kerning(isRecording ? 1 : 2.5)
                            .foregroundColor(Color.white.opacity(isRecording ? 1 : 0.3))
                    }
                }
            }
            .frame(width: 112, height: 112, alignment: .center)
            .scaleEffect(isRecording ? 0.96 : 1.2)
            .animation(.easeInOut(duration: 0.12), value: isRecording)
        }
        .onAppear {
            voice.requestPermissions { _ in }
        }
        .alert("Microphone access needed", isPresented: $permissionDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Onyx needs microphone and speech recognition access to hear you.")
        }
    }

    // MARK: - Actions

    private func startRecording() {
        if voice.permissionsGranted {
            beginRecordingUI()
        } else {
            voice.requestPermissions { granted in
                if granted {
                    beginRecordingUI()
                } else {
                    permissionDenied = true
                }
            }
        }
    }

    private func beginRecordingUI() {
        isRecording = true
        onListeningChanged(true)
        voice.startRecording()

        // Slide the cancel button in shortly after recording begins —
        // a small delay makes it feel like a deliberate reveal rather
        // than everything happening at once.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation { cancelButtonVisible = true }
        }
    }

    private func finishAndSend() {
        withAnimation { cancelButtonVisible = false }
        isRecording = false
        onListeningChanged(false)
        voice.stopRecording()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let finalText = voice.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if finalText.isEmpty {
                NotificationCenter.default.post(
                    name: .voiceError,
                    object: "Didn't catch that"
                )
            } else {
                onFinishedRecording(finalText)
            }
        }
    }

    private func cancelRecording() {
        withAnimation { cancelButtonVisible = false }
        isRecording = false
        onListeningChanged(false)
        // cancel: true discards without processing the transcript.
        voice.stopRecording(cancel: true)
    }
}

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()
        PTTButton(
            onListeningChanged: { listening in
                #if DEBUG
                print("listening: \(listening)")
                #endif
            },
            onFinishedRecording: { transcript in
                #if DEBUG
                print("sent")
                #endif
            }
        )
    }
}
*/
