//
//  OnboardingView.swift
//  Onyx
//
//  Created on 2026/06/21.
//

import SwiftUI
import FirebaseAuth

struct OnboardingView: View {
    @EnvironmentObject var authViewModel: AuthViewModel

    var startAt: Step = .landing
    var onComplete: (_ yourName: String, _ onyxNickname: String, _ hasConsentedToAISharing: Bool) -> Void = { _, _, _ in }

    var onExistingUserSignedIn: () -> Void = {}

    enum Step: Hashable, Comparable {
        case landing
        case intro
        case nickname
        case memoriesIntro

        var order: Int {
            switch self {
            case .landing:       return 0
            case .intro:         return 1
            case .nickname:      return 2
            case .memoriesIntro: return 3
            }
        }

        static func < (lhs: Step, rhs: Step) -> Bool {
            lhs.order < rhs.order
        }
    }

    @State private var step: Step = .landing
    @State private var didCompleteAuth = false

    // Set the moment either sign-in button is tapped on LandingView —
    // those buttons are disabled until the consent checkbox is
    // checked, so by the time either closure fires, consent has
    // already genuinely been given. Threaded through to the final
    // onComplete the same way pendingYourName/pendingOnyxNickname
    // already are, rather than writing it to Firestore separately.
    @State private var didConsentToAISharing = false

    @State private var pendingYourName     = ""
    @State private var pendingOnyxNickname = ""

    // Computed once, shared across NicknameView and MemoriesIntroView —
    // one source of truth for the step counter. Consent no longer
    // being its own screen drops the total by one.
    private var totalOnboardingSteps: Int {
        let nameProvided = authViewModel.appleProvidedName
        let isSkipping = nameProvided != nil && !(nameProvided?.isEmpty ?? true)
        return isSkipping ? 2 : 3
    }

    var body: some View {
        ZStack {
            switch step {
            case .landing:
                LandingView(
                    onSignInApple: {
                        didConsentToAISharing = true
                        authViewModel.signInWithApple()
                    },
                    onSignInGoogle: {
                        didConsentToAISharing = true
                        authViewModel.signInWithGoogle()
                    }
                )
                .transition(.opacity)
                .id(Step.landing)

            case .intro:
                IntroView(
                    onContinue: {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            step = .nickname
                        }
                    }
                )
                .transition(.opacity)
                .id(Step.intro)

            case .nickname:
                NicknameView(
                    onComplete: { yourName, onyxNickname in
                        pendingYourName     = yourName
                        pendingOnyxNickname = onyxNickname
                        withAnimation(.easeInOut(duration: 0.3)) {
                            step = .memoriesIntro
                        }
                    },
                    initialYourName: authViewModel.appleProvidedName,
                    totalSteps: totalOnboardingSteps
                )
                .transition(.opacity)
                .id(Step.nickname)

            case .memoriesIntro:
                MemoriesIntroView(
                    onComplete: {
                        onComplete(pendingYourName, pendingOnyxNickname, didConsentToAISharing)
                    },
                    stepLabel: "\(totalOnboardingSteps) of \(totalOnboardingSteps)",
                    uid: authViewModel.userSession?.uid
                )
                .transition(.opacity)
                .id(Step.memoriesIntro)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: step)
        .onAppear {
            step = startAt
            if startAt >= .intro {
                didCompleteAuth = true
            }
        }
        .onChange(of: authViewModel.currentUser) { _, user in
            guard user != nil,
                  !didCompleteAuth,
                  case .landing = step
            else { return }

            didCompleteAuth = true

            if authViewModel.needsOnboarding {
                withAnimation(.easeInOut(duration: 0.3)) {
                    step = .intro
                }
            } else {
                onExistingUserSignedIn()
            }
        }
        .onChange(of: authViewModel.errorMessage) { _, message in
            guard let message else { return }
            NotificationCenter.default.post(name: .voiceError, object: message)
            authViewModel.errorMessage = nil
        }
    }
}

#Preview {
    OnboardingView()
        .environmentObject(AuthViewModel())
}

/*
import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var authViewModel: AuthViewModel

    var startAt: Step = .landing
    var onComplete: (_ yourName: String, _ onyxNickname: String, _ hasConsentedToAISharing: Bool) -> Void = { _, _, _ in }

    var onExistingUserSignedIn: () -> Void = {}

    enum Step: Hashable, Comparable {
        case landing
        case intro
        case nickname
        case consent
        case memoriesIntro

        var order: Int {
            switch self {
            case .landing:       return 0
            case .intro:         return 1
            case .nickname:      return 2
            case .consent:       return 3
            case .memoriesIntro: return 4
            }
        }

        static func < (lhs: Step, rhs: Step) -> Bool {
            lhs.order < rhs.order
        }
    }

    @State private var step: Step = .landing
    @State private var didCompleteAuth = false

    @State private var pendingYourName     = ""
    @State private var pendingOnyxNickname = ""

    // Computed once, shared across NicknameView, ConsentView, and
    // MemoriesIntroView — one source of truth for the step counter.
    private var totalOnboardingSteps: Int {
        let nameProvided = authViewModel.appleProvidedName
        let isSkipping = nameProvided != nil && !(nameProvided?.isEmpty ?? true)
        return isSkipping ? 3 : 4
    }

    var body: some View {
        ZStack {
            switch step {
            case .landing:
                // MERGED — LandingView now houses the actual Apple/Google
                // sign-in buttons directly (previously it just navigated
                // to a separate AuthView step first). AuthView.Mode's
                // sign-in vs. create-account distinction was already
                // meaningless at the credential level — both led to the
                // identical screen and identical auth calls, so removing
                // that extra step removes a genuinely redundant tap, not
                // just a visual simplification.
                LandingView(
                    onSignInApple: {
                        authViewModel.signInWithApple()
                    },
                    onSignInGoogle: {
                        authViewModel.signInWithGoogle()
                    }
                )
                .transition(.opacity)
                .id(Step.landing)

            case .intro:
                IntroView(
                    onContinue: {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            step = .nickname
                        }
                    }
                )
                .transition(.opacity)
                .id(Step.intro)

            case .nickname:
                NicknameView(
                    onComplete: { yourName, onyxNickname in
                        // Store names, then move to the consent step —
                        // the outer onComplete only fires once, from
                        // the very last step, with everything together.
                        pendingYourName     = yourName
                        pendingOnyxNickname = onyxNickname
                        withAnimation(.easeInOut(duration: 0.3)) {
                            step = .consent
                        }
                    },
                    initialYourName: authViewModel.appleProvidedName,
                    totalSteps: totalOnboardingSteps
                )
                .transition(.opacity)
                .id(Step.nickname)

            case .consent:
                ConsentView(
                    onComplete: {
                        withAnimation(.easeInOut(duration: 0.3)) {
                            step = .memoriesIntro
                        }
                    },
                    stepLabel: {
                        // Consent is the second-to-last step in the
                        // sequence, whatever the total happens to be.
                        let consentStepNumber = totalOnboardingSteps - 1
                        return "\(consentStepNumber) of \(totalOnboardingSteps)"
                    }()
                )
                .transition(.opacity)
                .id(Step.consent)

            case .memoriesIntro:
                MemoriesIntroView(
                    onComplete: {
                        onComplete(pendingYourName, pendingOnyxNickname, true)
                    },
                    stepLabel: "\(totalOnboardingSteps) of \(totalOnboardingSteps)"
                )
                .transition(.opacity)
                .id(Step.memoriesIntro)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: step)
        .onAppear {
            step = startAt
            if startAt >= .intro {
                didCompleteAuth = true
            }
        }
        .onChange(of: authViewModel.currentUser) { _, user in
            guard user != nil,
                  !didCompleteAuth,
                  case .landing = step
            else { return }

            didCompleteAuth = true

            if authViewModel.needsOnboarding {
                withAnimation(.easeInOut(duration: 0.3)) {
                    step = .intro
                }
            } else {
                onExistingUserSignedIn()
            }
        }
        .onChange(of: authViewModel.errorMessage) { _, message in
            guard let message else { return }
            NotificationCenter.default.post(name: .voiceError, object: message)
            authViewModel.errorMessage = nil
        }
    }
}

#Preview {
    OnboardingView()
        .environmentObject(AuthViewModel())
}
*/
