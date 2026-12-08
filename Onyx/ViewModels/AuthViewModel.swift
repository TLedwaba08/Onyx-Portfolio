//
//  AuthViewModel.swift
//  Onyx
//
//  Created on 2026/06/27.
//

import SwiftUI
import Combine
import FirebaseAuth
import FirebaseFirestore
import FirebaseCore
import GoogleSignIn
import AuthenticationServices
import CryptoKit

@MainActor
final class AuthViewModel: NSObject, ObservableObject {

    // MARK: - Firebase
    private let db = Firestore.firestore()

    // MARK: - OAuth
    private var currentNonce: String?
    private var authStateListenerHandle: AuthStateDidChangeListenerHandle?

    // MARK: - Published state
    @Published var isLoading                 = false
    @Published var errorMessage: String?

    /// True once the Firebase auth state check completes on launch.
    /// ContentView waits for this before deciding which screen to show
    /// so there is no flash of the wrong screen on cold start.
    @Published var didFinishInitialAuthCheck = false

    // MARK: - Session
    @Published var userSession: FirebaseAuth.User?
    @Published var currentUser: User?

    // MARK: - Onboarding gate
    /// True when the user is authenticated but has not completed onboarding.
    /// ContentView shows OnboardingView when this is true.
    @Published var needsOnboarding = false

    // MARK: - Streak (observed by HomeTopBar via environment)
    @Published var streakCount: Int     = 0
    @Published var isCheckedInToday: Bool = false

    // MARK: - Apple-provided name
    /// Apple only includes fullName on the user's VERY FIRST authorization
    /// ever — never on repeat sign-ins. Captured here, at the one moment
    /// it's actually available, so onboarding can skip asking for a name
    /// entirely when we already have it. Required per Apple Guideline 4 —
    /// apps must not re-prompt for information Sign in with Apple already
    /// provided.
    @Published var appleProvidedName: String?

    // MARK: - Init
    override init() {
        super.init()

        authStateListenerHandle = Auth.auth()
            .addStateDidChangeListener { [weak self] _, user in
                guard let self else { return }

                Task { @MainActor in
                    self.userSession = user

                    if let user {
                        await self.fetchUser(uid: user.uid)
                    } else {
                        self.currentUser    = nil
                        self.needsOnboarding = false
                    }

                    self.didFinishInitialAuthCheck = true
                }
            }
    }

    // MARK: - Google Sign-In
    func signInWithGoogle() {
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            errorMessage = "Missing Google Client ID."
            return
        }

        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config

        guard
            let scene  = UIApplication.shared.connectedScenes.first as? UIWindowScene,
            let rootVC = scene.windows.first?.rootViewController
        else {
            errorMessage = "Something went wrong. Try again."
            return
        }

        isLoading = true

        GIDSignIn.sharedInstance.signIn(withPresenting: rootVC) { [weak self] result, error in
            guard let self else { return }

            Task { @MainActor in
                if let error {
                    self.errorMessage = error.localizedDescription
                    self.isLoading    = false
                    return
                }

                guard
                    let user    = result?.user,
                    let idToken = user.idToken?.tokenString
                else {
                    self.errorMessage = "Google sign-in failed. Try again."
                    self.isLoading    = false
                    return
                }

                let credential = GoogleAuthProvider.credential(
                    withIDToken:  idToken,
                    accessToken:  user.accessToken.tokenString
                )

                do {
                    try await Auth.auth().signIn(with: credential)
                } catch {
                    self.errorMessage = error.localizedDescription
                }

                self.isLoading = false
            }
        }
    }

    // MARK: - Apple Sign-In
    func signInWithApple() {
        isLoading = true

        let nonce    = randomNonceString()
        currentNonce = nonce

        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce            = sha256(nonce)

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate                    = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }

    // MARK: - Sign Out
    func signOut() {
        try? Auth.auth().signOut()
        userSession              = nil
        currentUser              = nil
        needsOnboarding          = false
        streakCount              = 0
        isCheckedInToday         = false
        // Reset the initial auth check flag so ContentView re-evaluates
        // cleanly rather than sitting on a black splash screen.
        didFinishInitialAuthCheck = true
    }

    // MARK: - Delete Account (Apple App Store requirement)
    func deleteAccount() async throws {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: "Auth", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No authenticated user."]
            )
        }

        let uid = user.uid
        isLoading = true

        do {
            try await db.collection("users").document(uid).delete()
            try await user.delete()
            signOut()
        } catch {
            isLoading = false
            let nsError = error as NSError
            if nsError.code == AuthErrorCode.requiresRecentLogin.rawValue {
                signOut()
            }
            throw error
        }

        isLoading = false
    }

    // MARK: - Fetch User
    /// Reads the Firestore user document. If no document exists yet
    /// (first sign-in), creates a stub and marks onboarding as needed.
    func fetchUser(uid: String) async {
        do {
            let snapshot = try await db
                .collection("users")
                .document(uid)
                .getDocument()

            if snapshot.exists {
                let user        = try snapshot.data(as: User.self)
                currentUser     = user
                needsOnboarding = !user.hasCompletedOnboarding
                // FIXED — same class of bug as streakCount below:
                // isCheckedInToday also starts at a hardcoded default
                // (false) until checkAndUpdateStreak's async
                // recalculation completes, which is exactly why the
                // icon (driven by this property) stayed in its
                // unlit/grey state even after the text itself had
                // already been fixed to show the correct number
                // immediately. Seeded here using the same logic
                // checkAndUpdateStreak itself uses — was today already
                // logged as active on the last known-good document.
                let today = StreakService.todayString()
                isCheckedInToday = user.activeDays.contains(today)
                streakCount = user.streakCount
            } else {
                // First sign-in — create a minimal stub so Firestore
                // has a record, then let onboarding fill in the rest.
                let email = userSession?.email ?? ""
                let stub  = User.new(uid: uid, email: email)
                try db.collection("users").document(uid).setData(from: stub)
                currentUser     = stub
                needsOnboarding = true
                streakCount     = 0
                isCheckedInToday = false
            }
        } catch {
            errorMessage = "Couldn't load your profile. Try again."
            print("⚠️ fetchUser error")
        }
    }

    // MARK: - Complete Onboarding
    /// Called from ContentView once NicknameView hands back both names.
    /// Writes names to Firestore and clears the onboarding gate so the
    /// auth listener routes to HomeView on next launch.
    func completeOnboarding(yourName: String, onyxNickname: String, hasConsentedToAISharing: Bool) async {
        guard let uid = userSession?.uid else { return }

        isLoading = true

        let updates: [String: Any] = [
            "your_name":                yourName,
            "onyx_nickname":            onyxNickname,
            "has_completed_onboarding": true,
            "has_consented_to_ai_sharing": hasConsentedToAISharing,
            "updated_at":               Timestamp(date: Date()),
        ]

        do {
            try await db.collection("users").document(uid).updateData(updates)

            // Update local state immediately — no second Firestore read needed.
            currentUser?.yourName              = yourName
            currentUser?.onyxNickname          = onyxNickname
            currentUser?.hasCompletedOnboarding = true
            currentUser?.hasConsentedToAISharing = hasConsentedToAISharing
            needsOnboarding                    = false
        } catch {
            errorMessage = "Couldn't save your details. Try again."
            #if DEBUG
            print("⚠️ completeOnboarding error")
            #endif
        }

        isLoading = false
    }

    // MARK: - Streak
    /// Call on every app open (HomeView.onAppear).
    ///
    /// REBUILT: previously incremented streakCount from its own stored
    /// previous value each session — if even one Firestore write ever
    /// silently failed, that error was permanent, since nothing ever
    /// re-derived the count from real activity again. Now recomputes
    /// the streak fresh from activeDays every single time (the more
    /// reliably-updated source, since it's also written on every
    /// message sent, not just once per app session) — any past drift
    /// self-heals automatically, since nothing is trusted from a prior
    /// calculation. Also includes an automatic one-day grace period.
    @Published var justHitMilestone: Int? = nil

    /// True right after a grace day was used to save the streak —
    /// HomeView watches this to have Onyx acknowledge it in character
    /// ("missed yesterday, I'll let it slide") rather than silently
    /// protecting the streak with no acknowledgment at all.
    @Published var gracePeriodJustUsed = false

    // FIXED — iOS can fire scenePhase transitions to .active more than
    // once in quick succession (a known platform quirk). Without this
    // guard, two overlapping calls to checkAndUpdateStreak could both
    // read the same stale `currentUser` snapshot before either finished
    // mutating it, both independently concluding "a grace day was just
    // used," and both triggering the in-chat acknowledgment message —
    // the actual cause of the reported streak-message spam. This
    // ensures only one execution runs at a time; an overlapping call
    // simply returns immediately rather than re-reading stale state.
    private var isUpdatingStreak = false

    func checkAndUpdateStreak() async {
        guard !isUpdatingStreak else { return }
        isUpdatingStreak = true
        defer { isUpdatingStreak = false }

        guard let uid = userSession?.uid, let user = currentUser else { return }

        let today = StreakService.todayString()

        // Include today immediately for calculation purposes, even
        // before the write confirms — opening the app itself counts
        // as activity, matching the original behavior (not just
        // sending a message).
        var projectedActiveDays = Set(user.activeDays)
        projectedActiveDays.insert(today)

        let result = StreakService.computeStreakFromActiveDays(Array(projectedActiveDays))

        streakCount      = result.streak
        isCheckedInToday = true

        // FIXED AGAIN — previously compared against "today," but a
        // historical gap in activeDays never disappears, so every
        // future day's "today" would see "not yet acknowledged" for
        // the exact same permanent gap and fire again — the reported
        // repeat-forever bug. Now compares against the SPECIFIC date
        // of the missed day itself (result.graceDayDate), which is
        // fixed and never changes — once that exact date has been
        // acknowledged, it stays acknowledged permanently, regardless
        // of how many future days the calculation walks back through it.
        let alreadyAcknowledgedThisGap = result.graceDayDate != nil
            && user.lastGraceAcknowledgedDate == result.graceDayDate
        gracePeriodJustUsed = result.usedGraceDay && !alreadyAcknowledgedThisGap

        if gracePeriodJustUsed, let graceDayDate = result.graceDayDate {
            currentUser?.lastGraceAcknowledgedDate = graceDayDate
            // Recorded as early as possible, same discipline as the
            // greeting fix — minimizes the window where a genuinely
            // overlapping call could still see "not yet acknowledged."
            try? await db.collection("users").document(uid).updateData([
                "last_grace_acknowledged_date": graceDayDate
            ])
        }

        if StreakService.hasNewMilestone(streakCount: result.streak, lastMilestoneShown: user.lastMilestoneShown) {
            justHitMilestone = result.streak
        }

        let alreadyHadToday = user.activeDays.contains(today)
        let streakUnchanged = result.streak == user.streakCount

        // Still write today's activity even if the displayed streak
        // number happens to match what's already stored, so activeDays
        // (the actual source of truth) never silently misses a day.
        guard !alreadyHadToday || !streakUnchanged else { return }

        currentUser?.streakCount = result.streak
        if !alreadyHadToday {
            currentUser?.activeDays.append(today)
        }

        var updates: [String: Any] = [
            "streak_count": result.streak,
            "active_days":  FieldValue.arrayUnion([today]),
            "updated_at":   Timestamp(date: Date()),
        ]

        let currentLongest = user.longestStreak
        if result.streak > currentLongest {
            updates["longest_streak"] = result.streak
            currentUser?.longestStreak = result.streak
        }

        if let milestone = justHitMilestone {
            updates["last_milestone_shown"] = milestone
            currentUser?.lastMilestoneShown = milestone
        }

        do {
            try await db.collection("users").document(uid).updateData(updates)
        } catch {
            print("⚠️ checkAndUpdateStreak error")
            // No local rollback needed — since the NEXT check
            // recomputes fresh from activeDays rather than trusting
            // this session's value, a failed write here simply gets
            // corrected automatically next time, instead of silently
            // corrupting the count permanently the way the old
            // increment-based design did.
        }
    }

    // MARK: - Update Onyx Nickname (called from SettingsView)
    func updateOnyxNickname(_ nickname: String) async {        guard let uid = userSession?.uid else { return }

        do {
            try await db.collection("users").document(uid).updateData([
                "onyx_nickname": nickname,
                "updated_at":    Timestamp(date: Date()),
            ])
            currentUser?.onyxNickname = nickname
        } catch {
            errorMessage = "Couldn't update nickname. Try again."
            print("⚠️ updateOnyxNickname error")
        }
    }

    // MARK: - Nonce helpers (kept exactly from your original)
    private func randomNonceString(length: Int = 32) -> String {
        let charset   = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result    = ""
        var remaining = length

        while remaining > 0 {
            var random: UInt8 = 0
            let status = SecRandomCopyBytes(kSecRandomDefault, 1, &random)
            precondition(status == errSecSuccess)
            if random < charset.count {
                result.append(charset[Int(random)])
                remaining -= 1
            }
        }
        return result
    }

    private func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

// MARK: - Apple Delegate
extension AuthViewModel: ASAuthorizationControllerDelegate {

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard
            let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
            let tokenData  = credential.identityToken,
            let token      = String(data: tokenData, encoding: .utf8)
        else {
            errorMessage = "Apple sign-in failed. Try again."
            isLoading    = false
            return
        }

        if let nameComponents = credential.fullName {
            let formatter = PersonNameComponentsFormatter()
            let formatted = formatter.string(from: nameComponents)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !formatted.isEmpty {
                appleProvidedName = formatted
            }
        }

        let firebaseCredential = OAuthProvider.appleCredential(
            withIDToken: token,
            rawNonce:    currentNonce,
            fullName:    credential.fullName
        )

        Task {
            do {
                try await Auth.auth().signIn(with: firebaseCredential)
            } catch {
                self.errorMessage = error.localizedDescription
            }
            self.isLoading = false
        }
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        errorMessage = error.localizedDescription
        isLoading    = false
    }
}

// MARK: - Apple Presentation (kept exactly from your original)
extension AuthViewModel: ASAuthorizationControllerPresentationContextProviding {

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first ?? UIWindow()
    }
}

/*
import SwiftUI
import Combine
import FirebaseAuth
import FirebaseFirestore
import FirebaseCore
import GoogleSignIn
import AuthenticationServices
import CryptoKit

@MainActor
final class AuthViewModel: NSObject, ObservableObject {

    // MARK: - Firebase
    private let db = Firestore.firestore()

    // MARK: - OAuth
    private var currentNonce: String?
    private var authStateListenerHandle: AuthStateDidChangeListenerHandle?

    // MARK: - Published state
    @Published var isLoading                 = false
    @Published var errorMessage: String?

    /// True once the Firebase auth state check completes on launch.
    /// ContentView waits for this before deciding which screen to show
    /// so there is no flash of the wrong screen on cold start.
    @Published var didFinishInitialAuthCheck = false

    // MARK: - Session
    @Published var userSession: FirebaseAuth.User?
    @Published var currentUser: User?

    // MARK: - Onboarding gate
    /// True when the user is authenticated but has not completed onboarding.
    /// ContentView shows OnboardingView when this is true.
    @Published var needsOnboarding = false

    // MARK: - Streak (observed by HomeTopBar via environment)
    @Published var streakCount: Int     = 0
    @Published var isCheckedInToday: Bool = false

    // MARK: - Apple-provided name
    /// Apple only includes fullName on the user's VERY FIRST authorization
    /// ever — never on repeat sign-ins. Captured here, at the one moment
    /// it's actually available, so onboarding can skip asking for a name
    /// entirely when we already have it. Required per Apple Guideline 4 —
    /// apps must not re-prompt for information Sign in with Apple already
    /// provided.
    @Published var appleProvidedName: String?

    // MARK: - Init
    override init() {
        super.init()

        authStateListenerHandle = Auth.auth()
            .addStateDidChangeListener { [weak self] _, user in
                guard let self else { return }

                Task { @MainActor in
                    self.userSession = user

                    if let user {
                        await self.fetchUser(uid: user.uid)
                    } else {
                        self.currentUser    = nil
                        self.needsOnboarding = false
                    }

                    self.didFinishInitialAuthCheck = true
                }
            }
    }

    // MARK: - Google Sign-In
    func signInWithGoogle() {
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            errorMessage = "Missing Google Client ID."
            return
        }

        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config

        guard
            let scene  = UIApplication.shared.connectedScenes.first as? UIWindowScene,
            let rootVC = scene.windows.first?.rootViewController
        else {
            errorMessage = "Something went wrong. Try again."
            return
        }

        isLoading = true

        GIDSignIn.sharedInstance.signIn(withPresenting: rootVC) { [weak self] result, error in
            guard let self else { return }

            Task { @MainActor in
                if let error {
                    self.errorMessage = error.localizedDescription
                    self.isLoading    = false
                    return
                }

                guard
                    let user    = result?.user,
                    let idToken = user.idToken?.tokenString
                else {
                    self.errorMessage = "Google sign-in failed. Try again."
                    self.isLoading    = false
                    return
                }

                let credential = GoogleAuthProvider.credential(
                    withIDToken:  idToken,
                    accessToken:  user.accessToken.tokenString
                )

                do {
                    try await Auth.auth().signIn(with: credential)
                } catch {
                    self.errorMessage = error.localizedDescription
                }

                self.isLoading = false
            }
        }
    }

    // MARK: - Apple Sign-In
    func signInWithApple() {
        isLoading = true

        let nonce    = randomNonceString()
        currentNonce = nonce

        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce            = sha256(nonce)

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate                    = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }

    // MARK: - Sign Out
    func signOut() {
        try? Auth.auth().signOut()
        userSession              = nil
        currentUser              = nil
        needsOnboarding          = false
        streakCount              = 0
        isCheckedInToday         = false
        // Reset the initial auth check flag so ContentView re-evaluates
        // cleanly rather than sitting on a black splash screen.
        didFinishInitialAuthCheck = true
    }

    // MARK: - Delete Account (Apple App Store requirement)
    func deleteAccount() async throws {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: "Auth", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No authenticated user."]
            )
        }

        let uid = user.uid
        isLoading = true

        do {
            try await db.collection("users").document(uid).delete()
            try await user.delete()
            signOut()
        } catch {
            isLoading = false
            let nsError = error as NSError
            if nsError.code == AuthErrorCode.requiresRecentLogin.rawValue {
                signOut()
            }
            throw error
        }

        isLoading = false
    }

    // MARK: - Fetch User
    /// Reads the Firestore user document. If no document exists yet
    /// (first sign-in), creates a stub and marks onboarding as needed.
    func fetchUser(uid: String) async {
        do {
            let snapshot = try await db
                .collection("users")
                .document(uid)
                .getDocument()

            if snapshot.exists {
                let user        = try snapshot.data(as: User.self)
                currentUser     = user
                needsOnboarding = !user.hasCompletedOnboarding
            } else {
                // First sign-in — create a minimal stub so Firestore
                // has a record, then let onboarding fill in the rest.
                let email = userSession?.email ?? ""
                let stub  = User.new(uid: uid, email: email)
                try db.collection("users").document(uid).setData(from: stub)
                currentUser     = stub
                needsOnboarding = true
            }
        } catch {
            errorMessage = "Couldn't load your profile. Try again."
            print("⚠️ fetchUser error")
        }
    }

    // MARK: - Complete Onboarding
    /// Called from ContentView once NicknameView hands back both names.
    /// Writes names to Firestore and clears the onboarding gate so the
    /// auth listener routes to HomeView on next launch.
    func completeOnboarding(yourName: String, onyxNickname: String, hasConsentedToAISharing: Bool) async {
        guard let uid = userSession?.uid else { return }

        isLoading = true

        let updates: [String: Any] = [
            "your_name":                yourName,
            "onyx_nickname":            onyxNickname,
            "has_completed_onboarding": true,
            "has_consented_to_ai_sharing": hasConsentedToAISharing,
            "updated_at":               Timestamp(date: Date()),
        ]

        do {
            try await db.collection("users").document(uid).updateData(updates)

            // Update local state immediately — no second Firestore read needed.
            currentUser?.yourName              = yourName
            currentUser?.onyxNickname          = onyxNickname
            currentUser?.hasCompletedOnboarding = true
            currentUser?.hasConsentedToAISharing = hasConsentedToAISharing
            needsOnboarding                    = false
        } catch {
            errorMessage = "Couldn't save your details. Try again."
            #if DEBUG
            print("⚠️ completeOnboarding error")
            #endif
        }

        isLoading = false
    }

    // MARK: - Streak
    /// Call on every app open (HomeView.onAppear).
    ///
    /// REBUILT: previously incremented streakCount from its own stored
    /// previous value each session — if even one Firestore write ever
    /// silently failed, that error was permanent, since nothing ever
    /// re-derived the count from real activity again. Now recomputes
    /// the streak fresh from activeDays every single time (the more
    /// reliably-updated source, since it's also written on every
    /// message sent, not just once per app session) — any past drift
    /// self-heals automatically, since nothing is trusted from a prior
    /// calculation. Also includes an automatic one-day grace period.
    @Published var justHitMilestone: Int? = nil

    /// True right after a grace day was used to save the streak —
    /// HomeView watches this to have Onyx acknowledge it in character
    /// ("missed yesterday, I'll let it slide") rather than silently
    /// protecting the streak with no acknowledgment at all.
    @Published var gracePeriodJustUsed = false

    func checkAndUpdateStreak() async {
        guard let uid = userSession?.uid, let user = currentUser else { return }

        let today = StreakService.todayString()

        // Include today immediately for calculation purposes, even
        // before the write confirms — opening the app itself counts
        // as activity, matching the original behavior (not just
        // sending a message).
        var projectedActiveDays = Set(user.activeDays)
        projectedActiveDays.insert(today)

        let result = StreakService.computeStreakFromActiveDays(Array(projectedActiveDays))

        streakCount      = result.streak
        isCheckedInToday = true
        gracePeriodJustUsed = result.usedGraceDay

        if StreakService.hasNewMilestone(streakCount: result.streak, lastMilestoneShown: user.lastMilestoneShown) {
            justHitMilestone = result.streak
        }

        let alreadyHadToday = user.activeDays.contains(today)
        let streakUnchanged = result.streak == user.streakCount

        // Still write today's activity even if the displayed streak
        // number happens to match what's already stored, so activeDays
        // (the actual source of truth) never silently misses a day.
        guard !alreadyHadToday || !streakUnchanged else { return }

        currentUser?.streakCount = result.streak
        if !alreadyHadToday {
            currentUser?.activeDays.append(today)
        }

        var updates: [String: Any] = [
            "streak_count": result.streak,
            "active_days":  FieldValue.arrayUnion([today]),
            "updated_at":   Timestamp(date: Date()),
        ]

        let currentLongest = user.longestStreak
        if result.streak > currentLongest {
            updates["longest_streak"] = result.streak
            currentUser?.longestStreak = result.streak
        }

        if let milestone = justHitMilestone {
            updates["last_milestone_shown"] = milestone
            currentUser?.lastMilestoneShown = milestone
        }

        do {
            try await db.collection("users").document(uid).updateData(updates)
        } catch {
            print("⚠️ checkAndUpdateStreak error")
            // No local rollback needed — since the NEXT check
            // recomputes fresh from activeDays rather than trusting
            // this session's value, a failed write here simply gets
            // corrected automatically next time, instead of silently
            // corrupting the count permanently the way the old
            // increment-based design did.
        }
    }

    // MARK: - Update Onyx Nickname (called from SettingsView)
    func updateOnyxNickname(_ nickname: String) async {        guard let uid = userSession?.uid else { return }

        do {
            try await db.collection("users").document(uid).updateData([
                "onyx_nickname": nickname,
                "updated_at":    Timestamp(date: Date()),
            ])
            currentUser?.onyxNickname = nickname
        } catch {
            errorMessage = "Couldn't update nickname. Try again."
            print("⚠️ updateOnyxNickname error")
        }
    }

    // MARK: - Nonce helpers (kept exactly from your original)
    private func randomNonceString(length: Int = 32) -> String {
        let charset   = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result    = ""
        var remaining = length

        while remaining > 0 {
            var random: UInt8 = 0
            let status = SecRandomCopyBytes(kSecRandomDefault, 1, &random)
            precondition(status == errSecSuccess)
            if random < charset.count {
                result.append(charset[Int(random)])
                remaining -= 1
            }
        }
        return result
    }

    private func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

// MARK: - Apple Delegate
extension AuthViewModel: ASAuthorizationControllerDelegate {

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard
            let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
            let tokenData  = credential.identityToken,
            let token      = String(data: tokenData, encoding: .utf8)
        else {
            errorMessage = "Apple sign-in failed. Try again."
            isLoading    = false
            return
        }

        if let nameComponents = credential.fullName {
            let formatter = PersonNameComponentsFormatter()
            let formatted = formatter.string(from: nameComponents)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !formatted.isEmpty {
                appleProvidedName = formatted
            }
        }

        let firebaseCredential = OAuthProvider.appleCredential(
            withIDToken: token,
            rawNonce:    currentNonce,
            fullName:    credential.fullName
        )

        Task {
            do {
                try await Auth.auth().signIn(with: firebaseCredential)
            } catch {
                self.errorMessage = error.localizedDescription
            }
            self.isLoading = false
        }
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        errorMessage = error.localizedDescription
        isLoading    = false
    }
}

// MARK: - Apple Presentation (kept exactly from your original)
extension AuthViewModel: ASAuthorizationControllerPresentationContextProviding {

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first ?? UIWindow()
    }
}
*/

/*
import SwiftUI
import Combine
import FirebaseAuth
import FirebaseFirestore
import FirebaseCore
import GoogleSignIn
import AuthenticationServices
import CryptoKit

@MainActor
final class AuthViewModel: NSObject, ObservableObject {

    // MARK: - Firebase
    private let db = Firestore.firestore()

    // MARK: - OAuth
    private var currentNonce: String?
    private var authStateListenerHandle: AuthStateDidChangeListenerHandle?

    // MARK: - Published state
    @Published var isLoading                 = false
    @Published var errorMessage: String?

    /// True once the Firebase auth state check completes on launch.
    /// ContentView waits for this before deciding which screen to show
    /// so there is no flash of the wrong screen on cold start.
    @Published var didFinishInitialAuthCheck = false

    // MARK: - Session
    @Published var userSession: FirebaseAuth.User?
    @Published var currentUser: User?

    // MARK: - Onboarding gate
    /// True when the user is authenticated but has not completed onboarding.
    /// ContentView shows OnboardingView when this is true.
    @Published var needsOnboarding = false

    // MARK: - Streak (observed by HomeTopBar via environment)
    @Published var streakCount: Int     = 0
    @Published var isCheckedInToday: Bool = false

    // MARK: - Apple-provided name
    /// Apple only includes fullName on the user's VERY FIRST authorization
    /// ever — never on repeat sign-ins. Captured here, at the one moment
    /// it's actually available, so onboarding can skip asking for a name
    /// entirely when we already have it. Required per Apple Guideline 4 —
    /// apps must not re-prompt for information Sign in with Apple already
    /// provided.
    @Published var appleProvidedName: String?

    // MARK: - Init
    override init() {
        super.init()

        authStateListenerHandle = Auth.auth()
            .addStateDidChangeListener { [weak self] _, user in
                guard let self else { return }

                Task { @MainActor in
                    self.userSession = user

                    if let user {
                        await self.fetchUser(uid: user.uid)
                    } else {
                        self.currentUser    = nil
                        self.needsOnboarding = false
                    }

                    self.didFinishInitialAuthCheck = true
                }
            }
    }

    // MARK: - Google Sign-In
    func signInWithGoogle() {
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            errorMessage = "Missing Google Client ID."
            return
        }

        let config = GIDConfiguration(clientID: clientID)
        GIDSignIn.sharedInstance.configuration = config

        guard
            let scene  = UIApplication.shared.connectedScenes.first as? UIWindowScene,
            let rootVC = scene.windows.first?.rootViewController
        else {
            errorMessage = "Something went wrong. Try again."
            return
        }

        isLoading = true

        GIDSignIn.sharedInstance.signIn(withPresenting: rootVC) { [weak self] result, error in
            guard let self else { return }

            Task { @MainActor in
                if let error {
                    self.errorMessage = error.localizedDescription
                    self.isLoading    = false
                    return
                }

                guard
                    let user    = result?.user,
                    let idToken = user.idToken?.tokenString
                else {
                    self.errorMessage = "Google sign-in failed. Try again."
                    self.isLoading    = false
                    return
                }

                let credential = GoogleAuthProvider.credential(
                    withIDToken:  idToken,
                    accessToken:  user.accessToken.tokenString
                )

                do {
                    try await Auth.auth().signIn(with: credential)
                } catch {
                    self.errorMessage = error.localizedDescription
                }

                self.isLoading = false
            }
        }
    }

    // MARK: - Apple Sign-In
    func signInWithApple() {
        isLoading = true

        let nonce    = randomNonceString()
        currentNonce = nonce

        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce            = sha256(nonce)

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate                    = self
        controller.presentationContextProvider = self
        controller.performRequests()
    }

    // MARK: - Sign Out
    func signOut() {
        try? Auth.auth().signOut()
        userSession              = nil
        currentUser              = nil
        needsOnboarding          = false
        streakCount              = 0
        isCheckedInToday         = false
        // Reset the initial auth check flag so ContentView re-evaluates
        // cleanly rather than sitting on a black splash screen.
        didFinishInitialAuthCheck = true
    }

    // MARK: - Delete Account (Apple App Store requirement)
    func deleteAccount() async throws {
        guard let user = Auth.auth().currentUser else {
            throw NSError(
                domain: "Auth", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "No authenticated user."]
            )
        }

        let uid = user.uid
        isLoading = true

        do {
            try await db.collection("users").document(uid).delete()
            try await user.delete()
            signOut()
        } catch {
            isLoading = false
            let nsError = error as NSError
            if nsError.code == AuthErrorCode.requiresRecentLogin.rawValue {
                signOut()
            }
            throw error
        }

        isLoading = false
    }

    // MARK: - Fetch User
    /// Reads the Firestore user document. If no document exists yet
    /// (first sign-in), creates a stub and marks onboarding as needed.
    func fetchUser(uid: String) async {
        do {
            let snapshot = try await db
                .collection("users")
                .document(uid)
                .getDocument()

            if snapshot.exists {
                let user        = try snapshot.data(as: User.self)
                currentUser     = user
                needsOnboarding = !user.hasCompletedOnboarding
            } else {
                // First sign-in — create a minimal stub so Firestore
                // has a record, then let onboarding fill in the rest.
                let email = userSession?.email ?? ""
                let stub  = User.new(uid: uid, email: email)
                try db.collection("users").document(uid).setData(from: stub)
                currentUser     = stub
                needsOnboarding = true
            }
        } catch {
            errorMessage = "Couldn't load your profile. Try again."
            print("⚠️ fetchUser error")
        }
    }

    // MARK: - Complete Onboarding
    /// Called from ContentView once NicknameView hands back both names.
    /// Writes names to Firestore and clears the onboarding gate so the
    /// auth listener routes to HomeView on next launch.
    func completeOnboarding(yourName: String, onyxNickname: String, hasConsentedToAISharing: Bool) async {
        guard let uid = userSession?.uid else { return }

        isLoading = true

        let updates: [String: Any] = [
            "your_name":                yourName,
            "onyx_nickname":            onyxNickname,
            "has_completed_onboarding": true,
            "has_consented_to_ai_sharing": hasConsentedToAISharing,
            "updated_at":               Timestamp(date: Date()),
        ]

        do {
            try await db.collection("users").document(uid).updateData(updates)

            // Update local state immediately — no second Firestore read needed.
            currentUser?.yourName              = yourName
            currentUser?.onyxNickname          = onyxNickname
            currentUser?.hasCompletedOnboarding = true
            currentUser?.hasConsentedToAISharing = hasConsentedToAISharing
            needsOnboarding                    = false
        } catch {
            errorMessage = "Couldn't save your details. Try again."
            #if DEBUG
            print("⚠️ completeOnboarding error")
            #endif
        }

        isLoading = false
    }

    // MARK: - Streak
    /// Call on every app open (HomeView.onAppear).
    /// Reads current streak from the local user model, computes the update,
    /// writes back to Firestore only if something changed, and publishes
    /// the new values so HomeTopBar reflects them immediately.
    @Published var justHitMilestone: Int? = nil

    func checkAndUpdateStreak() async {
        guard let uid  = userSession?.uid,
              let user = currentUser else { return }

        let result = StreakService.computeStreak(
            currentStreak: user.streakCount,
            lastActiveDay: user.lastActiveDay
        )

        streakCount       = result.newStreak
        isCheckedInToday  = result.isCheckedInToday

        // Check for a new 7-day milestone before writing lastMilestoneShown,
        // so HomeView can compare against the pre-update value.
        if StreakService.hasNewMilestone(
            streakCount: result.newStreak,
            lastMilestoneShown: user.lastMilestoneShown
        ) {
            justHitMilestone = result.newStreak
        }

        guard result.didChange else { return }

        currentUser?.streakCount   = result.newStreak
        currentUser?.lastActiveDay = result.newLastActiveDay

        var updates: [String: Any] = [
            "streak_count":    result.newStreak,
            "last_active_day": result.newLastActiveDay,
            "updated_at":      Timestamp(date: Date()),
            "active_days":     FieldValue.arrayUnion([result.newLastActiveDay]),
        ]

        // Update the permanent personal-best if this streak just beat it.
        let currentLongest = user.longestStreak
        if result.newStreak > currentLongest {
            updates["longest_streak"] = result.newStreak
            currentUser?.longestStreak = result.newStreak
        }

        if let milestone = justHitMilestone {
            updates["last_milestone_shown"] = milestone
            currentUser?.lastMilestoneShown = milestone
        }

        do {
            try await db.collection("users").document(uid).updateData(updates)
        } catch {
            print("⚠️ checkAndUpdateStreak error")
        }
    }

    // MARK: - Update Onyx Nickname (called from SettingsView)
    func updateOnyxNickname(_ nickname: String) async {        guard let uid = userSession?.uid else { return }

        do {
            try await db.collection("users").document(uid).updateData([
                "onyx_nickname": nickname,
                "updated_at":    Timestamp(date: Date()),
            ])
            currentUser?.onyxNickname = nickname
        } catch {
            errorMessage = "Couldn't update nickname. Try again."
            print("⚠️ updateOnyxNickname error")
        }
    }

    // MARK: - Nonce helpers (kept exactly from your original)
    private func randomNonceString(length: Int = 32) -> String {
        let charset   = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result    = ""
        var remaining = length

        while remaining > 0 {
            var random: UInt8 = 0
            let status = SecRandomCopyBytes(kSecRandomDefault, 1, &random)
            precondition(status == errSecSuccess)
            if random < charset.count {
                result.append(charset[Int(random)])
                remaining -= 1
            }
        }
        return result
    }

    private func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

// MARK: - Apple Delegate
extension AuthViewModel: ASAuthorizationControllerDelegate {

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        guard
            let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
            let tokenData  = credential.identityToken,
            let token      = String(data: tokenData, encoding: .utf8)
        else {
            errorMessage = "Apple sign-in failed. Try again."
            isLoading    = false
            return
        }

        if let nameComponents = credential.fullName {
            let formatter = PersonNameComponentsFormatter()
            let formatted = formatter.string(from: nameComponents)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !formatted.isEmpty {
                appleProvidedName = formatted
            }
        }

        let firebaseCredential = OAuthProvider.appleCredential(
            withIDToken: token,
            rawNonce:    currentNonce,
            fullName:    credential.fullName
        )

        Task {
            do {
                try await Auth.auth().signIn(with: firebaseCredential)
            } catch {
                self.errorMessage = error.localizedDescription
            }
            self.isLoading = false
        }
    }

    func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: Error
    ) {
        errorMessage = error.localizedDescription
        isLoading    = false
    }
}

// MARK: - Apple Presentation (kept exactly from your original)
extension AuthViewModel: ASAuthorizationControllerPresentationContextProviding {

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first ?? UIWindow()
    }
}
*/
