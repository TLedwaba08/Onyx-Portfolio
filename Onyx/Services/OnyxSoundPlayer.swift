//
//  OnyxSoundPlayer.swift
//  Onyx
//
//  Created on 2026/09/08.
//

//  REVERTED from a custom AVAudioEngine graph back to plain
//  AVAudioPlayer — two attempts at manually keeping an AVAudioEngine's
//  connection format in sync with the shared session (which
//  VoiceInputManager and VoiceOutputManager both independently
//  reconfigure) both failed in real testing. AVAudioEngine requires
//  reconciling multiple layers of hardware format that don't
//  automatically adapt when other components change the session
//  underneath it. AVAudioPlayer is a higher-level API that handles
//  this internally per-play, without needing a persistent graph that
//  can go stale — far more reliable, even though it can't as reliably
//  guarantee gain above 1.0 as a dedicated mixer would.

import AVFoundation

enum OnyxTapSoundType {
    case openMouth
    case closedMouth
}

enum OnyxSoundPlayer {

    static let shared = InternalPlayer()

    private static let openMouthIndices: [Int]   = [1, 2, 3, 4, 5, 6]
    private static let closedMouthIndices: [Int] = [7, 8, 9]

    @discardableResult
    static func playRandomTap() -> OnyxTapSoundType {
        let playOpenMouth = Bool.random()
        let pool = playOpenMouth ? openMouthIndices : closedMouthIndices
        let index = pool.randomElement() ?? (playOpenMouth ? 1 : 7)
        shared.play(index: index)
        return playOpenMouth ? .openMouth : .closedMouth
    }

    final class InternalPlayer {
        fileprivate init() {}

        private var player: AVAudioPlayer?
        private let candidateExtensions = ["wav", "caf", "aiff", "mp3"]

        // AVAudioPlayer.volume isn't officially documented to exceed
        // 1.0, but real-world testing shows it often does provide
        // genuine extra gain in practice on real hardware — a starting
        // estimate, not a precisely measured match against his actual
        // speaking voice. Adjust based on how it actually sounds.
        private let gainBoost: Float = 1.8

        func play(index: Int) {
            guard let url = findURL(for: index) else {
                #if DEBUG
                print("⚠️ OnyxSoundPlayer: couldn't find onyx_tap_\(index) in any expected format")
                #endif
                return
            }

            guard OnyxAudioSession.activatePlaybackBaseline() else { return }

            do {
                player = try AVAudioPlayer(contentsOf: url)
                player?.volume = gainBoost
                player?.play()
            } catch {
                #if DEBUG
                print("⚠️ OnyxSoundPlayer failed to play onyx_tap_\(index)")
                #endif
            }
        }

        private func findURL(for index: Int) -> URL? {
            for ext in candidateExtensions {
                if let url = Bundle.main.url(forResource: "onyx_tap_\(index)", withExtension: ext, subdirectory: "Sounds")
                    ?? Bundle.main.url(forResource: "onyx_tap_\(index)", withExtension: ext) {
                    return url
                }
            }
            return nil
        }
    }
}
/*
//  Switched from AudioServicesPlaySystemSound to AVAudioPlayer —
//  system sounds play through the Ringer/Alerts volume category, a
//  completely separate channel from Media volume, which is what the
//  physical volume buttons control during normal use and what Onyx's
//  actual voice (also AVAudioPlayer-based) already correctly respects.
//  That mismatch was the root cause of both "no audio" (ringer volume
//  muted/low, independent of media volume) and "not adjustable via the
//  volume buttons" — this fixes both by using the same audio path as
//  real voice output.

import AVFoundation

/// Which mouth behavior a given tap sound should trigger — "yeah" and
/// "what" are real short words (small mouth movement fits), "hmmm" is
/// a closed-mouth hum (shouldn't visibly open the mouth at all).
enum OnyxTapSoundType {
    case openMouth
    case closedMouth
}

enum OnyxSoundPlayer {

    static let shared = InternalPlayer()

    // Mapping based on the actual content of each clip:
    // 1, 2, 6 = "yeah" / 3, 4, 5 = "what" (both open-mouth words)
    // 7, 8, 9 = "hmmm" (closed-mouth hum)
    private static let openMouthIndices: [Int]   = [1, 2, 3, 4, 5, 6]
    private static let closedMouthIndices: [Int] = [7, 8, 9]

    /// Plays one random tap-reaction clip and returns which mouth
    /// behavior it calls for, so the caller can animate accordingly.
    @discardableResult
    static func playRandomTap() -> OnyxTapSoundType {
        let playOpenMouth = Bool.random()
        let pool = playOpenMouth ? openMouthIndices : closedMouthIndices
        let index = pool.randomElement() ?? (playOpenMouth ? 1 : 7)
        shared.play(index: index)
        return playOpenMouth ? .openMouth : .closedMouth
    }

    final class InternalPlayer {
        fileprivate init() {}

        private var player: AVAudioPlayer?
        private let candidateExtensions = ["wav", "caf", "aiff", "mp3"]

        func play(index: Int) {
            guard let url = findURL(for: index) else {
                #if DEBUG
                print("⚠️ OnyxSoundPlayer: couldn't find onyx_tap_\(index) in any expected format")
                #endif
                return
            }

            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
                try AVAudioSession.sharedInstance().setActive(true)

                player = try AVAudioPlayer(contentsOf: url)
                player?.play()
            } catch {
                #if DEBUG
                print("⚠️ OnyxSoundPlayer failed to play onyx_tap_\(index)")
                #endif
            }
        }

        private func findURL(for index: Int) -> URL? {
            for ext in candidateExtensions {
                if let url = Bundle.main.url(forResource: "onyx_tap_\(index)", withExtension: ext, subdirectory: "Sounds")
                    ?? Bundle.main.url(forResource: "onyx_tap_\(index)", withExtension: ext) {
                    return url
                }
            }
            return nil
        }
    }
}
*/

/*
//  Uses AudioToolbox's system-sound API rather than AVAudioPlayer —
//  the right, low-latency choice for tiny local clips like these
//  (instant playback, no player instance overhead per tap). Officially
//  expects .caf, .aiff, or .wav — mp3 support through this specific
//  API is inconsistent, so this tries multiple extensions in order of
//  reliability. If your clips are currently .mp3 and nothing plays,
//  that's very likely why — worth converting to .wav or .caf.

import AVFoundation

final class OnyxSoundPlayer {

    static let shared = OnyxSoundPlayer()
    private init() {}

    // Retained as a property, not a local variable — AVAudioPlayer
    // must stay alive for the duration of playback. A local `let`
    // instance would risk ARC deallocating it mid-clip, cutting audio
    // short or silently failing to play at all.
    private var player: AVAudioPlayer?

    private let candidateExtensions = ["wav", "caf", "aiff", "mp3"]

    /// Plays one random tap-reaction clip. Silently does nothing if no
    /// matching file is found or playback fails — a missing/broken
    /// sound file should never crash or block the actual tap interaction.
    static func playRandomTap() {
        shared.play()
    }

    private func play() {
        let index = Int.random(in: 1...9)
        guard let url = findURL(for: index) else {
            #if DEBUG
            print("⚠️ OnyxSoundPlayer: couldn't find onyx_tap_\(index) in any expected format")
            #endif
            return
        }

        do {
            // .mixWithOthers so this never interrupts or gets
            // interrupted by anything else already playing (e.g. if a
            // tap somehow lands right as a voice reply starts).
            try AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)

            player = try AVAudioPlayer(contentsOf: url)
            player?.play()
        } catch {
            #if DEBUG
            print("⚠️ OnyxSoundPlayer failed to play onyx_tap_\(index)")
            #endif
        }
    }

    private func findURL(for index: Int) -> URL? {
        for ext in candidateExtensions {
            if let url = Bundle.main.url(forResource: "onyx_tap_\(index)", withExtension: ext, subdirectory: "Sounds")
                ?? Bundle.main.url(forResource: "onyx_tap_\(index)", withExtension: ext) {
                return url
            }
        }
        return nil
    }
}
*/
