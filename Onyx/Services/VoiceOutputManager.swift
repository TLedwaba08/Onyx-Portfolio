//
//  VoiceOutputManager.swift
//  Onyx
//
//  Created on 2026/06/17.
//

//  Rewritten to use cloud Text-to-Speech (Google Cloud TTS via Cloud
//  Function) instead of on-device AVSpeechSynthesizer. Two real
//  benefits over the old approach:
//  1. No more voice-download gate — cloud TTS never requires the user
//     to install anything, unlike Apple's Enhanced-quality voices.
//  2. Mouth animation now driven by REAL audio amplitude (via
//     AVAudioPlayer metering) instead of estimated word timing —
//     should look more accurate, not just equivalent.
//
//  Tradeoff, stated honestly: this reintroduces a network dependency
//  for voice specifically. Acceptable since generating the reply text
//  itself already requires network — voice failing alongside a network
//  outage isn't a new failure mode, just an extension of an existing one.

import Foundation
import AVFoundation
import Combine
import FirebaseFunctions

@MainActor
final class VoiceOutputManager: NSObject, ObservableObject {

    @Published var isSpeaking = false
    @Published var smoothedLevel: CGFloat = 0
    @Published var hasStartedSpeaking = false

    // Checked via direct polling (see tickLevel below), not KVO — see
    // that method for why.
    @Published var isVolumeZero = false

    private lazy var functions = Functions.functions()
    private var audioPlayer: AVAudioPlayer?
    private var levelTask: Task<Void, Never>?

    // Light smoothing so mouth movement doesn't look jittery even
    // though it's now driven by real (somewhat noisy) audio amplitude.
    private var currentLevel: CGFloat = 0

    // Same fix as VoiceInputManager — see that file for the full
    // explanation of why this observer is needed. Wrapped in a
    // MainActor Task since NotificationCenter's closure isn't
    // guaranteed to fire on the main thread, and this class is
    // @MainActor-isolated.
    private var interruptionObserver: NSObjectProtocol?

    override init() {
        super.init()

        isVolumeZero = AVAudioSession.sharedInstance().outputVolume == 0

        // Uses the shared baseline — see OnyxAudioSession.swift for why
        // this must be IDENTICAL to what OnyxSoundPlayer uses. Previously
        // used .default mode with NO options here, while OnyxSoundPlayer
        // used [.mixWithOthers] — that mismatch meant every handoff
        // between speaking and tapping still forced a full route
        // reconfiguration even though neither ever deactivated.
        OnyxAudioSession.activatePlaybackBaseline()

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: nil
        ) { notification in
            guard
                let userInfo = notification.userInfo,
                let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                let type = AVAudioSession.InterruptionType(rawValue: typeValue),
                type == .began
            else { return }

            // FIXED — weak self was previously captured in this outer
            // closure, then referenced again inside the nested Task,
            // which Swift 6's strict concurrency checker correctly
            // flags as an error (a weak reference being read across a
            // concurrency boundary twice). Capturing weak self directly
            // on the Task itself — exactly at the point it crosses into
            // the concurrent, @MainActor-isolated context — resolves it.
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }
    }

    deinit {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
    }

    /// Generates and plays Onyx's spoken reply via the cloud TTS Cloud
    /// Function. `isSubscribed` should reflect whether the user is
    /// GENUINELY paying (not currently in a free trial) — determined by
    /// the caller (ChatViewModel already has this exact logic for the
    /// message cap, reused here rather than duplicated) — since trial
    /// users get the same Neural2 voice as free users, matching the
    /// "free/trial tier" plan.
    func speak(_ text: String, isSubscribed: Bool) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        stop() // interrupt any currently-playing reply first

        // Uses the shared baseline — same rationale as init(). This is
        // still needed here even though init() already set it once,
        // since VoiceInputManager may have switched the session to
        // .playAndRecord in the meantime for recording.
        guard OnyxAudioSession.activatePlaybackBaseline() else {
            throw URLError(.cannotCreateFile)
        }

        let payload: [String: Any] = [
            "text": trimmed,
            "isSubscribed": isSubscribed,
        ]

        let result = try await functions.httpsCallable("textToSpeech").call(payload)

        guard
            let data = result.data as? [String: Any],
            let audioBase64 = data["audioBase64"] as? String,
            let audioData = Data(base64Encoded: audioBase64)
        else {
            throw URLError(.cannotParseResponse)
        }

        let player = try AVAudioPlayer(data: audioData)
        player.delegate = self
        player.volume = 1.0
        player.isMeteringEnabled = true
        audioPlayer = player

        guard player.play() else {
            throw URLError(.cannotDecodeContentData)
        }

        isSpeaking = true
        hasStartedSpeaking = true
        startLevelLoop()
    }

    func stop() {
        audioPlayer?.stop()
        audioPlayer = nil
        resetLevel()
        isSpeaking = false
        hasStartedSpeaking = false
    }

    // MARK: - Level loop (real audio metering, not estimated timing)
    // Uses an async Task loop rather than Timer — Timer's fire closure
    // isn't guaranteed actor-isolated at the point of capture even with
    // [weak self], which Swift 6's strict concurrency checker correctly
    // flags as an error for a @MainActor-isolated class. A Task loop
    // stays properly actor-isolated throughout since the whole body
    // runs within one @MainActor Task context.
    private func startLevelLoop() {
        currentLevel = 0
        levelTask?.cancel()
        levelTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                self.tickLevel()
                try? await Task.sleep(nanoseconds: UInt64(1.0 / 30.0 * 1_000_000_000))
            }
        }
    }

    private func tickLevel() {
        guard let player = audioPlayer, player.isPlaying else { return }
        player.updateMeters()

        // Polled here directly rather than via KVO — AVAudioSession's
        // outputVolume change notification is a well-documented,
        // notoriously unreliable API that often simply doesn't fire
        // consistently across devices and iOS versions, regardless of
        // whether the observer is implemented correctly. This loop is
        // already running 30 times a second during playback for mouth
        // metering, so piggybacking a direct poll here guarantees a
        // fresh, accurate read every fraction of a second, immune to
        // whether the "did it change" notification ever actually fires.
        isVolumeZero = AVAudioSession.sharedInstance().outputVolume == 0

        let db = player.averagePower(forChannel: 0)

        // Noise gate — this was the actual bug causing "bounces without
        // closing." Compressed cloud TTS audio has a raised noise floor
        // even during natural pauses between words, so without a hard
        // cutoff, the averaged level never dips low enough to register
        // as true silence — the mouth just hovers open the whole time
        // instead of snapping shut in gaps. Anything below this
        // threshold gets forced to fully closed, no gradual fade.
        let silenceThresholdDb: Float = -35
        let maxDb: Float = -8

        let normalized: CGFloat
        if db < silenceThresholdDb {
            normalized = 0
        } else {
            let clamped = max(silenceThresholdDb, min(maxDb, db))
            normalized = CGFloat((clamped - silenceThresholdDb) / (maxDb - silenceThresholdDb))
        }

        // Asymmetric smoothing — opens fast (reacts quickly when sound
        // starts), closes even faster (snaps shut convincingly in gaps
        // rather than lingering open). This attack/release asymmetry is
        // what makes lip sync read as alive rather than a slow blob.
        let smoothingFactor: CGFloat = normalized > currentLevel ? 0.5 : 0.6
        currentLevel += (normalized - currentLevel) * smoothingFactor
        smoothedLevel = currentLevel
    }

    private func resetLevel() {
        levelTask?.cancel()
        levelTask = nil
        currentLevel  = 0
        smoothedLevel = 0
    }
}

// MARK: - AVAudioPlayerDelegate
extension VoiceOutputManager: AVAudioPlayerDelegate {

    nonisolated func audioPlayerDidFinishPlaying(
        _ player: AVAudioPlayer,
        successfully flag: Bool
    ) {
        Task { @MainActor in
            // FIXED — previously called setActive(false) here. Combined
            // with VoiceInputManager and OnyxSoundPlayer each
            // independently deactivating/reactivating the SAME shared
            // session with different categories, this created a rapid
            // teardown/rebuild churn that destabilized the underlying
            // RemoteIO hardware unit — the real cause of the AURemoteIO
            // "0 Hz" failures (confirmed since switching playback APIs
            // never fixed it; the problem was upstream in the session,
            // not in how audio was played). None of these three
            // managers need to fully deactivate for an internal handoff
            // to another one of OUR OWN components — each already
            // switches category cleanly before it plays, which is
            // sufficient. Genuine external interruptions (calls,
            // backgrounding) are handled by iOS regardless.
            self.resetLevel()
            self.isSpeaking = false
            self.hasStartedSpeaking = false
            self.audioPlayer = nil
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(
        _ player: AVAudioPlayer,
        error: Error?
    ) {
        Task { @MainActor in
            #if DEBUG
            print("🔊 Audio decode error")
            #endif
            self.resetLevel()
            self.isSpeaking = false
            self.hasStartedSpeaking = false
            self.audioPlayer = nil
        }
    }
}

/*
//  Rewritten to use cloud Text-to-Speech (Google Cloud TTS via Cloud
//  Function) instead of on-device AVSpeechSynthesizer. Two real
//  benefits over the old approach:
//  1. No more voice-download gate — cloud TTS never requires the user
//     to install anything, unlike Apple's Enhanced-quality voices.
//  2. Mouth animation now driven by REAL audio amplitude (via
//     AVAudioPlayer metering) instead of estimated word timing —
//     should look more accurate, not just equivalent.
//
//  Tradeoff, stated honestly: this reintroduces a network dependency
//  for voice specifically. Acceptable since generating the reply text
//  itself already requires network — voice failing alongside a network
//  outage isn't a new failure mode, just an extension of an existing one.

import Foundation
import AVFoundation
import Combine
import FirebaseFunctions

@MainActor
final class VoiceOutputManager: NSObject, ObservableObject {

    @Published var isSpeaking = false
    @Published var smoothedLevel: CGFloat = 0
    @Published var hasStartedSpeaking = false

    // Checked via direct polling (see tickLevel below), not KVO — see
    // that method for why.
    @Published var isVolumeZero = false

    private lazy var functions = Functions.functions()
    private var audioPlayer: AVAudioPlayer?
    private var levelTask: Task<Void, Never>?

    // Light smoothing so mouth movement doesn't look jittery even
    // though it's now driven by real (somewhat noisy) audio amplitude.
    private var currentLevel: CGFloat = 0

    override init() {
        super.init()

        isVolumeZero = AVAudioSession.sharedInstance().outputVolume == 0

        // Uses the shared baseline — see OnyxAudioSession.swift for why
        // this must be IDENTICAL to what OnyxSoundPlayer uses. Previously
        // used .default mode with NO options here, while OnyxSoundPlayer
        // used [.mixWithOthers] — that mismatch meant every handoff
        // between speaking and tapping still forced a full route
        // reconfiguration even though neither ever deactivated.
        OnyxAudioSession.activatePlaybackBaseline()
    }

    /// Generates and plays Onyx's spoken reply via the cloud TTS Cloud
    /// Function. `isSubscribed` should reflect whether the user is
    /// GENUINELY paying (not currently in a free trial) — determined by
    /// the caller (ChatViewModel already has this exact logic for the
    /// message cap, reused here rather than duplicated) — since trial
    /// users get the same Neural2 voice as free users, matching the
    /// "free/trial tier" plan.
    func speak(_ text: String, isSubscribed: Bool) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        stop() // interrupt any currently-playing reply first

        // Uses the shared baseline — same rationale as init(). This is
        // still needed here even though init() already set it once,
        // since VoiceInputManager may have switched the session to
        // .playAndRecord in the meantime for recording.
        guard OnyxAudioSession.activatePlaybackBaseline() else {
            throw URLError(.cannotCreateFile)
        }

        let payload: [String: Any] = [
            "text": trimmed,
            "isSubscribed": isSubscribed,
        ]

        let result = try await functions.httpsCallable("textToSpeech").call(payload)

        guard
            let data = result.data as? [String: Any],
            let audioBase64 = data["audioBase64"] as? String,
            let audioData = Data(base64Encoded: audioBase64)
        else {
            throw URLError(.cannotParseResponse)
        }

        let player = try AVAudioPlayer(data: audioData)
        player.delegate = self
        player.volume = 1.0
        player.isMeteringEnabled = true
        audioPlayer = player

        guard player.play() else {
            throw URLError(.cannotDecodeContentData)
        }

        isSpeaking = true
        hasStartedSpeaking = true
        startLevelLoop()
    }

    func stop() {
        audioPlayer?.stop()
        audioPlayer = nil
        resetLevel()
        isSpeaking = false
        hasStartedSpeaking = false
    }

    // MARK: - Level loop (real audio metering, not estimated timing)
    // Uses an async Task loop rather than Timer — Timer's fire closure
    // isn't guaranteed actor-isolated at the point of capture even with
    // [weak self], which Swift 6's strict concurrency checker correctly
    // flags as an error for a @MainActor-isolated class. A Task loop
    // stays properly actor-isolated throughout since the whole body
    // runs within one @MainActor Task context.
    private func startLevelLoop() {
        currentLevel = 0
        levelTask?.cancel()
        levelTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                self.tickLevel()
                try? await Task.sleep(nanoseconds: UInt64(1.0 / 30.0 * 1_000_000_000))
            }
        }
    }

    private func tickLevel() {
        guard let player = audioPlayer, player.isPlaying else { return }
        player.updateMeters()

        // Polled here directly rather than via KVO — AVAudioSession's
        // outputVolume change notification is a well-documented,
        // notoriously unreliable API that often simply doesn't fire
        // consistently across devices and iOS versions, regardless of
        // whether the observer is implemented correctly. This loop is
        // already running 30 times a second during playback for mouth
        // metering, so piggybacking a direct poll here guarantees a
        // fresh, accurate read every fraction of a second, immune to
        // whether the "did it change" notification ever actually fires.
        isVolumeZero = AVAudioSession.sharedInstance().outputVolume == 0

        let db = player.averagePower(forChannel: 0)

        // Noise gate — this was the actual bug causing "bounces without
        // closing." Compressed cloud TTS audio has a raised noise floor
        // even during natural pauses between words, so without a hard
        // cutoff, the averaged level never dips low enough to register
        // as true silence — the mouth just hovers open the whole time
        // instead of snapping shut in gaps. Anything below this
        // threshold gets forced to fully closed, no gradual fade.
        let silenceThresholdDb: Float = -35
        let maxDb: Float = -8

        let normalized: CGFloat
        if db < silenceThresholdDb {
            normalized = 0
        } else {
            let clamped = max(silenceThresholdDb, min(maxDb, db))
            normalized = CGFloat((clamped - silenceThresholdDb) / (maxDb - silenceThresholdDb))
        }

        // Asymmetric smoothing — opens fast (reacts quickly when sound
        // starts), closes even faster (snaps shut convincingly in gaps
        // rather than lingering open). This attack/release asymmetry is
        // what makes lip sync read as alive rather than a slow blob.
        let smoothingFactor: CGFloat = normalized > currentLevel ? 0.5 : 0.6
        currentLevel += (normalized - currentLevel) * smoothingFactor
        smoothedLevel = currentLevel
    }

    private func resetLevel() {
        levelTask?.cancel()
        levelTask = nil
        currentLevel  = 0
        smoothedLevel = 0
    }
}

// MARK: - AVAudioPlayerDelegate
extension VoiceOutputManager: AVAudioPlayerDelegate {

    nonisolated func audioPlayerDidFinishPlaying(
        _ player: AVAudioPlayer,
        successfully flag: Bool
    ) {
        Task { @MainActor in
            // FIXED — previously called setActive(false) here. Combined
            // with VoiceInputManager and OnyxSoundPlayer each
            // independently deactivating/reactivating the SAME shared
            // session with different categories, this created a rapid
            // teardown/rebuild churn that destabilized the underlying
            // RemoteIO hardware unit — the real cause of the AURemoteIO
            // "0 Hz" failures (confirmed since switching playback APIs
            // never fixed it; the problem was upstream in the session,
            // not in how audio was played). None of these three
            // managers need to fully deactivate for an internal handoff
            // to another one of OUR OWN components — each already
            // switches category cleanly before it plays, which is
            // sufficient. Genuine external interruptions (calls,
            // backgrounding) are handled by iOS regardless.
            self.resetLevel()
            self.isSpeaking = false
            self.hasStartedSpeaking = false
            self.audioPlayer = nil
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(
        _ player: AVAudioPlayer,
        error: Error?
    ) {
        Task { @MainActor in
            #if DEBUG
            print("🔊 Audio decode error")
            #endif
            self.resetLevel()
            self.isSpeaking = false
            self.hasStartedSpeaking = false
            self.audioPlayer = nil
        }
    }
}
*/
