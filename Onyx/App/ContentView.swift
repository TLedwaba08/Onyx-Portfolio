//
//  ContentView.swift
//  Onyx
//
//  Created on 2026/06/13.
//

import SwiftUI
import SuperwallKit

struct ContentView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @EnvironmentObject var settings: UserSettings

    @State private var onboardingLocked = false

    // Which onboarding entry point we committed to on this launch.
    // Once set, never changes mid-session so OnboardingView isn't recreated.
    @State private var onboardingStartAt: OnboardingView.Step = .landing
    @State private var showingOnboarding = false

    var body: some View {
        Group {
            if !authViewModel.didFinishInitialAuthCheck {
                // Waiting for Firebase
                Color.black.ignoresSafeArea()

            } else if showingOnboarding {
                // Onboarding in progress — use the committed entry point.
                // Never switch branches mid-flow even if needsOnboarding changes.
                OnboardingView(
                    startAt: onboardingStartAt,
                    onComplete: { yourName, onyxNickname, hasConsentedToAISharing in
                        Task {
                            await authViewModel.completeOnboarding(
                                yourName:     yourName,
                                onyxNickname: onyxNickname,
                                hasConsentedToAISharing: hasConsentedToAISharing
                            )
                            syncUserSettings()
                            showingOnboarding = false
                            onboardingLocked  = false

                            let granted = await NotificationManager.shared.requestPermission()
                            settings.notifyDaily = granted

                            // Show the paywall right as onboarding wraps up —
                            // the standard trial-first pattern. User can
                            // dismiss via the X (no trial starts, they become
                            // a regular capped free user) or select a plan
                            // (real trial starts through Apple's purchase flow).
                            Superwall.shared.register(placement: "onboarding_complete")
                        }
                    },
                    onExistingUserSignedIn: {
                        // Returning user signed in through the landing/auth
                        // screens — they already completed onboarding on a
                        // previous install/session, so skip straight to
                        // HomeView instead of making them re-enter names.
                        syncUserSettings()
                        showingOnboarding = false
                        onboardingLocked  = false
                    }
                )

            } else if !authViewModel.needsOnboarding && authViewModel.userSession != nil {
                // Fully authenticated and onboarded — straight to HomeView.
                // No voice-download gate needed anymore: Onyx's voice now
                // comes from cloud TTS (Google Cloud Text-to-Speech via
                // Cloud Function), which never requires the user to
                // install anything on-device. The old VoiceRequiredView
                // blocking screen and its "is the Enhanced voice
                // downloaded" check were specific to the previous
                // AVSpeechSynthesizer-based approach and no longer apply.
                HomeView()
                    .onAppear {
                        onboardingLocked = false
                        syncUserSettings()
                    }

            } else {
                Color.black.ignoresSafeArea()
            }
        }
        // Determine onboarding entry point once auth check completes —
        // then lock it so no subsequent state changes can alter it.
        .onChange(of: authViewModel.didFinishInitialAuthCheck) { _, done in
            guard done, !onboardingLocked else { return }

            if authViewModel.userSession == nil {
                // Not signed in — start from landing
                onboardingStartAt = .landing
                showingOnboarding = true
                onboardingLocked  = true
            } else if authViewModel.needsOnboarding {
                // Signed in but incomplete — start from intro
                onboardingStartAt = .intro
                showingOnboarding = true
                onboardingLocked  = true
            }
            // If fully onboarded, the HomeView branch handles it naturally
        }
        // When user signs out or deletes account, route cleanly back to
        // LandingView. Previously this only cleared the lock flags without
        // re-arming showingOnboarding, which left the user stuck on a
        // black screen (the final `else` branch) since the only place
        // that normally sets showingOnboarding = true is the initial
        // didFinishInitialAuthCheck transition, which never fires again.
        .onChange(of: authViewModel.userSession) { _, session in
            if session == nil {
                onboardingStartAt = .landing
                showingOnboarding = true
                onboardingLocked  = true
            }
        }
        // When onboarding completes and needsOnboarding flips to false,
        // don't do anything — the onComplete callback already handles routing.
        .onChange(of: authViewModel.errorMessage) { _, message in
            guard let message,
                  authViewModel.userSession != nil,
                  !authViewModel.needsOnboarding else { return }
            NotificationCenter.default.post(name: .voiceError, object: message)
            authViewModel.errorMessage = nil
        }
    }

    private func syncUserSettings() {
        guard let user = authViewModel.currentUser else { return }
        settings.nickname    = user.onyxNickname
        settings.displayName = user.yourName
    }
}

#Preview {
    ContentView()
        .environmentObject(AuthViewModel())
        .environmentObject(UserSettings())
}
