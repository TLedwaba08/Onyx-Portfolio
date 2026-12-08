//
//  VoiceInputManager.swift
//  Onyx
//
//  Created on 2026/06/17.
//

@preconcurrency import Speech
import Foundation
import AVFoundation
import Combine

// Not @MainActor — audio engine work runs on audioQueue.
// @Published updates are explicitly dispatched to main where needed.
final class VoiceInputManager: ObservableObject {

    @Published var isRecording = false
    @Published var transcript = ""
    @Published var errorMessage: String?

    // Dedicated serial queue for all audio engine work — keeps it off
    // the main thread entirely and serialises start/stop so they can
    // never overlap each other.
    private let audioQueue = DispatchQueue(label: "com.onyx.audioengine", qos: .userInitiated)

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    // audioEngine is accessed only on audioQueue — nonisolated from MainActor.
    private let audioEngine = AVAudioEngine()

    private(set) var permissionsGranted = false

    // FIXED — neither manager previously listened for iOS's own
    // interruption notification at all. A phone call or alarm forcibly
    // takes over the audio hardware without asking the app first, and
    // without this observer, isRecording/isSpeaking had no way of ever
    // knowing that happened — the UI stayed frozen showing whatever was
    // true the instant before the interruption, since nothing ever told
    // it otherwise. This just cancels cleanly when one begins, matching
    // exactly what stopRecording already does for a normal cancel.
    private var interruptionObserver: NSObjectProtocol?

    init() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard
                let userInfo = notification.userInfo,
                let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                let type = AVAudioSession.InterruptionType(rawValue: typeValue),
                type == .began
            else { return }

            // FIXED — dispatched explicitly to main here, rather than
            // calling stopRecording directly from whatever thread the
            // system delivers this notification on (not guaranteed to
            // be main). Even though stopRecording's own property writes
            // were already wrapped in DispatchQueue.main.async
            // internally, entering the function itself from a
            // background thread was still enough to trigger Combine's
            // "publishing changes from background threads" warning.
            // Matches the same pattern VoiceOutputManager's observer
            // already uses.
            DispatchQueue.main.async {
                self?.stopRecording(cancel: true)
            }
        }
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
    }

    // MARK: - Permissions
    func requestPermissions(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { speechStatus in
            AVAudioApplication.requestRecordPermission { micGranted in
                let granted = speechStatus == .authorized && micGranted
                DispatchQueue.main.async { [weak self] in
                    self?.permissionsGranted = granted
                    completion(granted)
                }
            }
        }
    }

    // MARK: - Error handling
    func emitError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.errorMessage = message
        }
        NotificationCenter.default.post(name: .voiceError, object: message)
    }

    // MARK: - Start Recording
    func startRecording() {
        // Tear down synchronously on audio queue before starting again.
        audioQueue.sync {
            if self.audioEngine.isRunning {
                self.audioEngine.stop()
            }
            self.audioEngine.inputNode.removeTap(onBus: 0)
            // FIXED — previously only called inputNode.reset() further
            // down, which is a known-insufficient half-measure for this
            // exact crash. audioEngine.reset() clears more of the
            // engine's internal rendering graph state, which matters
            // more now that interruption recovery introduces extra
            // session churn beyond a normal start-from-idle recording.
            self.audioEngine.reset()
        }

        // Reset recognition state
        DispatchQueue.main.async { [weak self] in
            self?.recognitionRequest = nil
            self?.recognitionTask = nil
            self?.transcript = ""
            self?.errorMessage = nil
        }

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            emitError("Not listening right now. Type instead.")
            return
        }

        audioQueue.async { [weak self] in
            guard let self else { return }

            let audioSession = AVAudioSession.sharedInstance()
            do {
                try audioSession.setCategory(
                    .playAndRecord,
                    mode: .measurement,
                    options: [.defaultToSpeaker, .duckOthers]
                )
                try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            } catch {
                self.emitError("Can't get to the mic. Try again.")
                print("🎤 Session error")
                return
            }

            // Explicit hardware settle after setActive — necessary when
            // transitioning from a recent AVSpeechSynthesizer playback session.
            Thread.sleep(forTimeInterval: 0.08)

            let inputNode = self.audioEngine.inputNode
            inputNode.reset()
            inputNode.removeTap(onBus: 0)

            let recordingFormat = inputNode.inputFormat(forBus: 0)

            guard recordingFormat.sampleRate > 0, recordingFormat.channelCount > 0 else {
                self.emitError("Mic's not cooperating. Give it a second.")
                return
            }

            // FIXED — installTap crashes with an uncatchable Objective-C
            // exception (not a Swift error) if the format it's given
            // doesn't match what the engine's current internal graph
            // actually expects. Since this can never be caught after
            // the fact, the only real fix is preventing it: re-querying
            // the format a second time, after a brief additional
            // settle, and confirming it's stable (unchanged between two
            // reads) before ever calling installTap. If it's still
            // shifting, back off with a clear error rather than risk
            // the crash — a recoverable failure is far better than an
            // uncatchable one.
            Thread.sleep(forTimeInterval: 0.05)
            let confirmedFormat = inputNode.inputFormat(forBus: 0)

            guard
                confirmedFormat.sampleRate == recordingFormat.sampleRate,
                confirmedFormat.channelCount == recordingFormat.channelCount,
                confirmedFormat.sampleRate > 0,
                confirmedFormat.channelCount > 0
            else {
                self.emitError("Mic's still settling. Try again in a second.")
                #if DEBUG
                print("🎤 Format unstable between reads — aborting tap install to avoid crash. First: \(recordingFormat), second: \(confirmedFormat)")
                #endif
                return
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            // CHANGED from true — on-device recognition is a smaller,
            // less accurate model by design (built for speed/privacy/
            // offline support), which was likely contributing directly
            // to the reported misrecognition issue. Server-based
            // recognition is meaningfully more accurate when a network
            // connection is available; iOS automatically falls back to
            // on-device if there's genuinely no connection, so this
            // doesn't break offline use, it just no longer forces the
            // less accurate path even when better recognition is available.
            request.requiresOnDeviceRecognition = false
            request.contextualStrings = ["Onyx", "Nyx"]

            inputNode.installTap(
                onBus: 0,
                bufferSize: 2048,
                format: confirmedFormat
            ) { buffer, _ in
                guard buffer.frameLength > 0 else { return }
                request.append(buffer)
            }

            self.audioEngine.prepare()

            do {
                try self.audioEngine.start()
            } catch {
                inputNode.removeTap(onBus: 0)
                self.emitError("That didn't start. Try again.")
                print("🎤 Engine start error")
                return
            }

            // Back to main to update published state and start recognition
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.recognitionRequest = request
                self.isRecording = true
                print("🎤 Recording started")

                self.recognitionTask = speechRecognizer.recognitionTask(
                    with: request
                ) { [weak self] result, error in
                    guard let self else { return }
                    if let result {
                        DispatchQueue.main.async {
                            self.transcript = result.bestTranscription.formattedString
                        }
                    }
                    if error != nil {
                        DispatchQueue.main.async {
                            self.stopRecording(cancel: false)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Stop Recording
    func stopRecording(cancel: Bool = false) {
        guard isRecording || cancel else { return }

        DispatchQueue.main.async { [weak self] in
            self?.isRecording = false
            // FIXED — an explicit cancel (interruption, or the user
            // backing out) previously left transcript holding whatever
            // was last transcribed, only ever cleared the NEXT time a
            // fresh recording started. That stale text stayed visible
            // in the UI in the meantime, with no valid way to send it
            // since recording had already genuinely stopped. Clearing
            // it here means nothing lingers even momentarily.
            if cancel {
                self?.transcript = ""
            }
        }

        recognitionRequest?.endAudio()
        recognitionTask?.finish()
        recognitionRequest = nil
        recognitionTask = nil

        audioQueue.async { [weak self] in
            guard let self else { return }
            if self.audioEngine.isRunning {
                self.audioEngine.stop()
            }
            self.audioEngine.inputNode.removeTap(onBus: 0)
            // Explicitly return to the shared playback baseline right
            // away, rather than leaving the session in .playAndRecord
            // until whatever happens next (speaking or a tap) deals
            // with it. This means VoiceOutputManager and OnyxSoundPlayer
            // always find the session already in the exact state they
            // need, rather than each having to force their own
            // reconfiguration from an unpredictable prior state.
            OnyxAudioSession.activatePlaybackBaseline()
        }
    }
}

/*
@preconcurrency import Speech
import Foundation
import AVFoundation
import Combine

// Not @MainActor — audio engine work runs on audioQueue.
// @Published updates are explicitly dispatched to main where needed.
final class VoiceInputManager: ObservableObject {

    @Published var isRecording = false
    @Published var transcript = ""
    @Published var errorMessage: String?

    // Dedicated serial queue for all audio engine work — keeps it off
    // the main thread entirely and serialises start/stop so they can
    // never overlap each other.
    private let audioQueue = DispatchQueue(label: "com.onyx.audioengine", qos: .userInitiated)

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    // audioEngine is accessed only on audioQueue — nonisolated from MainActor.
    private let audioEngine = AVAudioEngine()

    private(set) var permissionsGranted = false

    // MARK: - Permissions
    func requestPermissions(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { speechStatus in
            AVAudioApplication.requestRecordPermission { micGranted in
                let granted = speechStatus == .authorized && micGranted
                DispatchQueue.main.async { [weak self] in
                    self?.permissionsGranted = granted
                    completion(granted)
                }
            }
        }
    }

    // MARK: - Error handling
    func emitError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.errorMessage = message
        }
        NotificationCenter.default.post(name: .voiceError, object: message)
    }

    // MARK: - Start Recording
    func startRecording() {
        // Tear down synchronously on audio queue before starting again.
        audioQueue.sync {
            if self.audioEngine.isRunning {
                self.audioEngine.stop()
            }
            self.audioEngine.inputNode.removeTap(onBus: 0)
        }

        // Reset recognition state
        DispatchQueue.main.async { [weak self] in
            self?.recognitionRequest = nil
            self?.recognitionTask = nil
            self?.transcript = ""
            self?.errorMessage = nil
        }

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            emitError("Not listening right now. Type instead.")
            return
        }

        audioQueue.async { [weak self] in
            guard let self else { return }

            let audioSession = AVAudioSession.sharedInstance()
            do {
                try audioSession.setCategory(
                    .playAndRecord,
                    mode: .measurement,
                    options: [.defaultToSpeaker, .duckOthers]
                )
                try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
            } catch {
                self.emitError("Can't get to the mic. Try again.")
                print("🎤 Session error")
                return
            }

            // Explicit hardware settle after setActive — necessary when
            // transitioning from a recent AVSpeechSynthesizer playback session.
            Thread.sleep(forTimeInterval: 0.08)

            let inputNode = self.audioEngine.inputNode
            inputNode.reset()
            inputNode.removeTap(onBus: 0)

            let recordingFormat = inputNode.inputFormat(forBus: 0)

            guard recordingFormat.sampleRate > 0, recordingFormat.channelCount > 0 else {
                self.emitError("Mic's not cooperating. Give it a second.")
                return
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            // CHANGED from true — on-device recognition is a smaller,
            // less accurate model by design (built for speed/privacy/
            // offline support), which was likely contributing directly
            // to the reported misrecognition issue. Server-based
            // recognition is meaningfully more accurate when a network
            // connection is available; iOS automatically falls back to
            // on-device if there's genuinely no connection, so this
            // doesn't break offline use, it just no longer forces the
            // less accurate path even when better recognition is available.
            request.requiresOnDeviceRecognition = false
            request.contextualStrings = ["Onyx", "Nyx"]

            inputNode.installTap(
                onBus: 0,
                bufferSize: 2048,
                format: recordingFormat
            ) { buffer, _ in
                guard buffer.frameLength > 0 else { return }
                request.append(buffer)
            }

            self.audioEngine.prepare()

            do {
                try self.audioEngine.start()
            } catch {
                inputNode.removeTap(onBus: 0)
                self.emitError("That didn't start. Try again.")
                print("🎤 Engine start error")
                return
            }

            // Back to main to update published state and start recognition
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.recognitionRequest = request
                self.isRecording = true
                print("🎤 Recording started")

                self.recognitionTask = speechRecognizer.recognitionTask(
                    with: request
                ) { [weak self] result, error in
                    guard let self else { return }
                    if let result {
                        DispatchQueue.main.async {
                            self.transcript = result.bestTranscription.formattedString
                        }
                    }
                    if error != nil {
                        DispatchQueue.main.async {
                            self.stopRecording(cancel: false)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Stop Recording
    func stopRecording(cancel: Bool = false) {
        guard isRecording || cancel else { return }

        DispatchQueue.main.async { [weak self] in
            self?.isRecording = false
        }

        recognitionRequest?.endAudio()
        recognitionTask?.finish()
        recognitionRequest = nil
        recognitionTask = nil

        audioQueue.async { [weak self] in
            guard let self else { return }
            if self.audioEngine.isRunning {
                self.audioEngine.stop()
            }
            self.audioEngine.inputNode.removeTap(onBus: 0)
            // Explicitly return to the shared playback baseline right
            // away, rather than leaving the session in .playAndRecord
            // until whatever happens next (speaking or a tap) deals
            // with it. This means VoiceOutputManager and OnyxSoundPlayer
            // always find the session already in the exact state they
            // need, rather than each having to force their own
            // reconfiguration from an unpredictable prior state.
            OnyxAudioSession.activatePlaybackBaseline()
        }
    }
}
*/
