//
//  OnyxAudioSession.swift
//  Onyx
//
//  Created on 2026/09/11.
//


//  Centralizes the ONE shared session configuration used by every
//  pure-playback component in the app (Onyx's spoken replies, and tap
//  sounds). Previously VoiceOutputManager and OnyxSoundPlayer each
//  called setCategory with subtly different parameters (one had no
//  options, the other had .mixWithOthers) — even without ever
//  deactivating the session, calling setCategory again with DIFFERENT
//  parameters still forces iOS to reconfigure the audio route each
//  time, which was a second, separate source of the same churn
//  destabilizing playback. Routing both through this single shared
//  function means passing control between them requires zero
//  reconfiguration at all, since asking iOS to "set" an already-
//  identical active configuration is a cheap no-op. Centralized here
//  so these components can never silently drift apart from each other
//  again in the future.
//
//  VoiceInputManager (which genuinely needs a different category,
//  .playAndRecord, while actively recording) explicitly returns to
//  this exact baseline the moment recording stops, rather than
//  lingering in .playAndRecord until whatever happens next deals
//  with it.

import AVFoundation

enum OnyxAudioSession {

    @discardableResult
    static func activatePlaybackBaseline() -> Bool {
        do {
            try AVAudioSession.sharedInstance().setCategory(
                .playback, mode: .default, options: [.mixWithOthers]
            )
            try AVAudioSession.sharedInstance().setActive(true)
            return true
        } catch {
            #if DEBUG
            print("⚠️ OnyxAudioSession: failed to activate playback baseline")
            #endif
            return false
        }
    }
}
