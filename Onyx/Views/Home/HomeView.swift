//
//  HomeView.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI
import FirebaseFirestore
import FirebaseAuth

// MARK: - Home View
struct HomeView: View {
    @StateObject private var viewModel: ChatViewModel
    // Direct subscription to the SAME VoiceOutputManager instance
    // living inside viewModel — previously only accessed indirectly as
    // viewModel.voiceOutput, which is a @Published REFERENCE on
    // ChatViewModel. SwiftUI only re-renders when that reference
    // itself is reassigned (never happens after init), not when a
    // property INSIDE the referenced object changes. isVolumeZero was
    // updating correctly internally, but nothing told HomeView to
    // re-check it unless something else also happened to trigger a
    // render at the same moment. This gives HomeView its own genuine
    // subscription to voiceOutput's own @Published changes directly.
    @ObservedObject private var voiceOutput: VoiceOutputManager
    @EnvironmentObject var authViewModel: AuthViewModel
    @EnvironmentObject var settings: UserSettings
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let vm = ChatViewModel()
        _viewModel = StateObject(wrappedValue: vm)
        _voiceOutput = ObservedObject(wrappedValue: vm.voiceOutput)
    }

    private let proactiveService = ProactiveMessageService()
    private let conversationService = ConversationService()
    private let memoryConsolidationService = MemoryConsolidationService()

    @State private var bannerMessage: String?
    @State private var bannerToken: UUID?

    // Separate from the timed banner above — this one persists exactly
    // as long as BOTH conditions hold (volume at zero AND Onyx still
    // speaking), no fixed timer, disappearing the instant either
    // condition changes rather than after some arbitrary duration.
    @State private var volumeZeroBannerText: String?

    private var showVolumeZeroBanner: Bool {
        viewModel.voiceOutput.isVolumeZero && viewModel.isSpeaking
    }

    @State private var navigateToChat = false

    @State private var showStreakDetail = false
    @State private var milestoneToShow: Int? = nil
    @State private var appActiveSince: Date? = nil

    // Defense-in-depth against the same overlapping-.active-transition
    // issue fixed at its source in AuthViewModel.checkAndUpdateStreak —
    // this guards the notification-reaction/greeting/daydream chain
    // specifically, so it too can't run twice concurrently if iOS fires
    // .active more than once in quick succession.
    @State private var isProcessingActiveReconciliation = false

    // Set when the user opens the app by tapping the proactive
    // notification specifically (NotificationDelegate passes the
    // notification's own body text as the payload) — distinguishes
    // "opened via that specific notification" from any other app open,
    // so Onyx can react to having gotten their attention instead of
    // just repeating the same text a second time.
    @State private var openedViaNotificationTapText: String? = nil
    
    @State private var isProcessingStreakReconciliation = false

    func showBanner(_ text: String) {
        let token = UUID()
        bannerToken = token

        withAnimation(.spring(response: 0.4, dampingFraction: 0.8, blendDuration: 0)) {
            bannerMessage = text
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard bannerToken == token else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                bannerMessage = nil
            }
        }
    }

    // MARK: - Proactive message + screen time lifecycle
    private func handleScenePhaseChange(_ phase: ScenePhase) {
        guard let uid = authViewModel.userSession?.uid else { return }

        switch phase {
        case .background:
            if let since = appActiveSince {
                let elapsed = Int(Date().timeIntervalSince(since))
                Task { await conversationService.recordScreenTime(seconds: elapsed, uid: uid) }
            }
            appActiveSince = nil

            guard settings.notifyDaily else { return }
            Task {
                await proactiveService.handleAppBackgrounded(uid: uid)
            }

        case .active:
            appActiveSince = Date()

            Task {
                guard !isProcessingStreakReconciliation else { return }
                isProcessingStreakReconciliation = true
                defer { isProcessingStreakReconciliation = false }
                
                await authViewModel.checkAndUpdateStreak()
                // Keeps viewModel's own copy in sync too — previously
                // only set once in onAppear, which meant Onyx's
                // conversational awareness of the streak count could
                // freeze at its initial value if the app stayed running
                // across multiple days without a full relaunch.
                viewModel.streakCount = authViewModel.streakCount

                if let milestone = authViewModel.justHitMilestone {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    withAnimation { milestoneToShow = milestone }
                }

                // Grace-period acknowledgment — Onyx comments on it in
                // character rather than silently protecting the streak
                // with no acknowledgment at all.
                if authViewModel.gracePeriodJustUsed {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    viewModel.injectProactiveMessage(OnyxProactiveLines.randomGraceUsed())
                    authViewModel.gracePeriodJustUsed = false
                }

                // MOVED from .onAppear — that hook only fires once when
                // HomeView is first inserted into the hierarchy, not on
                // every return from background. That meant if someone
                // messaged Onyx mid-session (without a full app
                // relaunch), this never got a chance to re-evaluate and
                // correctly cancel an already-scheduled reminder, even
                // with the hasMessagedToday fix in place — the fix
                // itself was correct, but it was only ever being
                // called once per cold launch. Living here instead
                // means it re-checks every single time the app comes
                // to the foreground, the same reliability guarantee
                // already relied on for the other two proactive systems.
                let alreadyMessagedToday = await proactiveService.hasMessagedToday(uid: uid)

                if settings.notifyStreak, !alreadyMessagedToday, let nickname = authViewModel.currentUser?.onyxNickname {
                    let message = OnyxProactiveLines.randomStreakWarning()
                    await NotificationManager.shared.scheduleStreakReminder(
                        message: message,
                        onyxNickname: nickname
                    )
                } else {
                    NotificationManager.shared.cancelStreakReminder()
                }
            }

            Task {
                guard !isProcessingActiveReconciliation else { return }
                isProcessingActiveReconciliation = true
                defer { isProcessingActiveReconciliation = false }

                var didInjectSomething = false

                if settings.notifyDaily,
                   let pendingMessage = await proactiveService.handleAppForegrounded(uid: uid) {

                    try? await Task.sleep(nanoseconds: 400_000_000)

                    if let tappedText = openedViaNotificationTapText {
                        let reaction = await proactiveService.handleNotificationTapReaction(
                            originalText: tappedText,
                            uid: uid
                        )
                        viewModel.injectProactiveMessage(reaction)
                    } else {
                        viewModel.injectProactiveMessage(pendingMessage)
                    }
                    didInjectSomething = true
                } else {
                    NotificationManager.shared.cancelProactiveCheckIn()
                }

                openedViaNotificationTapText = nil

                // New-day greeting — checked FRESH, right here, right
                // now, rather than via a separately-managed flag with
                // its own timing (the earlier isNewDayForGreeting
                // approach had a real race: onAppear's synchronous
                // flag-setting wasn't guaranteed to beat scenePhase's
                // first .active transition on cold launch, which could
                // cause the greeting to silently never fire, or —
                // if .active fired twice in quick succession before the
                // flag was cleared — to fire late, after a real
                // conversation had already happened). A single fresh
                // Firestore check at the moment of use has no such window.
                var didGreet = false
                if !didInjectSomething {
                    let shouldGreet = await proactiveService.shouldShowNewDayGreeting(uid: uid)
                    if shouldGreet {
                        // FIXED — removed the artificial pacing delay
                        // that used to sit here. It existed purely for
                        // feel (avoiding the greeting feeling like it
                        // "popped in" too abruptly), but that's a much
                        // smaller cost than the real risk on the other
                        // side: generation takes a genuine network
                        // round-trip, and if the user starts typing
                        // before it completes, dailyMessageDate updates
                        // immediately and the greeting becomes
                        // permanently ineligible for the rest of that
                        // day — effectively never firing at all.
                        //
                        // isLoading set true immediately, before
                        // generation even starts — reusing the exact
                        // same "Onyx is thinking" indicator already
                        // shown during regular conversation, so there's
                        // visible feedback the instant the app opens,
                        // well before the greeting text itself arrives.
                        // This doesn't make generation faster, but it
                        // makes the user meaningfully less likely to
                        // type first while it's in flight — the same
                        // reason messaging apps show "typing..." rather
                        // than leaving a blank screen during a real wait.
                        viewModel.isLoading = true
                        if let greeting = await proactiveService.generateNewDayGreeting(uid: uid),
                           !greeting.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            // FIXED — previously only checked for nil,
                            // not for an empty (but non-nil) string. An
                            // empty response from generation still
                            // passed the old check, injecting a blank
                            // message bubble while still marking the
                            // greeting as "sent" and cancelling the
                            // streak reminder — for a greeting with no
                            // actual content. Regular text sending
                            // already guards against this exact case;
                            // the greeting path never had the same
                            // protection.
                            // Recorded BEFORE injecting into chat — as
                            // early as possible, to minimize the window
                            // where an overlapping check could still
                            // read "not yet greeted" and duplicate this.
                            await proactiveService.recordGreetingSentToday(uid: uid)
                            viewModel.injectProactiveMessage(greeting)
                            didGreet = true

                            // FIXED — a greeting only ever fires on the
                            // first open of a genuinely new day, and
                            // opening the app alone (regardless of
                            // whether a message follows) already secures
                            // that day's streak via checkAndUpdateStreak's
                            // own calculation. That means the moment a
                            // greeting fires, tonight's "don't lose your
                            // streak" reminder is already unnecessary —
                            // without this, someone who saw the greeting
                            // but never replied could still get warned
                            // about losing a streak that was, in fact,
                            // already safe.
                            NotificationManager.shared.cancelStreakReminder()
                        }
                        // Reset here, unconditionally, whether generation
                        // succeeded or not — otherwise a failed/empty
                        // generation would leave the thinking indicator
                        // stuck on indefinitely, with nothing left to
                        // ever turn it back off.
                        viewModel.isLoading = false
                    }
                }

                // Daydream — lowest priority in this chain, only gets a
                // chance if NEITHER a notification reaction NOR a
                // greeting already happened this open. Previously ran
                // on a continuous background schedule that couldn't
                // distinguish "genuinely away" from a brief pause mid-
                // conversation, which is why it sometimes fired at
                // jarring moments. Now it's a single, once-per-open
                // check, mutually exclusive with the other two things
                // that can happen right when the app opens.
                if !didInjectSomething && !didGreet {
                    if Double.random(in: 0...1) < 0.12 {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        NotificationCenter.default.post(name: .onyxTriggerDaydream, object: nil)
                    }
                }

                try? await Firestore.firestore()
                    .collection("users").document(uid)
                    .updateData(["last_opened_at": Timestamp(date: Date())])
            }

            Task {
                let didRun = await memoryConsolidationService.checkAndRunIfDue(uid: uid)
                if didRun {
                    await viewModel.refreshMemories()
                }
            }

        default:
            break
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color.onyxBG.ignoresSafeArea()

                VStack(spacing: 0) {
                    HomeTopBar(
                        onStreakTap: {
                            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                                showStreakDetail = true
                            }
                        }
                    )
                    Spacer()
                    CharacterStage(viewModel: viewModel)
                    Spacer()
                    HomeBottomControls(viewModel: viewModel)
                }
                .padding(.top, 8)

                if let message = bannerMessage {
                    TopBanner(text: message)
                        .padding(.top, 85)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity
                            )
                        )
                        .zIndex(999)
                        .frame(maxWidth: .infinity)
                }

                if showVolumeZeroBanner, let text = volumeZeroBannerText {
                    TopBanner(text: text)
                        .padding(.top, 85)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity
                            )
                        )
                        .zIndex(998)
                        .frame(maxWidth: .infinity)
                }

                if showStreakDetail {
                    StreakDetailCard(
                        activeDays: authViewModel.currentUser?.activeDays ?? [],
                        monthlyStats: authViewModel.currentUser?.monthlyStats ?? [:],
                        longestStreak: authViewModel.currentUser?.longestStreak ?? 0,
                        onDismiss: { showStreakDetail = false }
                    )
                    .zIndex(1000)
                    .transition(.opacity)
                }

                if let milestone = milestoneToShow {
                    MilestoneCelebrationOverlay(streakCount: milestone) {
                        milestoneToShow = nil
                        authViewModel.justHitMilestone = nil
                    }
                    .zIndex(1001)
                    .transition(.opacity)
                }
            }
            .navigationBarHidden(true)
            .preferredColorScheme(.dark)
            .onAppear {
                if let uid = authViewModel.userSession?.uid {
                    viewModel.setupSession(uid: uid)
                    Task { await viewModel.refreshMemories() }
                }

                viewModel.userName = settings.displayName
                viewModel.streakCount = authViewModel.currentUser?.streakCount ?? 0
                viewModel.hasSentFirstMessage = authViewModel.currentUser?.hasSentFirstMessage ?? true
                appActiveSince = Date()
            }
            .onReceive(NotificationCenter.default.publisher(for: .voiceError)) { notification in
                if let message = notification.object as? String {
                    showBanner(message)
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                handleScenePhaseChange(newPhase)
            }
            .onChange(of: showVolumeZeroBanner) { _, isShowing in
                // Captured once, right when the condition first becomes
                // true, rather than re-randomizing on every render while
                // it stays true — a stable line for the whole duration.
                if isShowing {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        volumeZeroBannerText = OnyxVolumeLines.random()
                    }
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        volumeZeroBannerText = nil
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .onyxNotificationTapped)) { notification in
                navigateToChat = true
                openedViaNotificationTapText = notification.object as? String
            }
            .onReceive(NotificationCenter.default.publisher(for: .onyxVoiceEditRequested)) { notification in
                if let transcript = notification.object as? String {
                    viewModel.pendingVoiceTranscript = transcript
                    navigateToChat = true
                }
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .onyxDebugInjectRequested)) { notification in
                if let message = notification.object as? String {
                    viewModel.injectProactiveMessage(message)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .onyxDebugTriggerSpeech)) { notification in
                if let text = notification.object as? String {
                    viewModel.debugTriggerSpeech(text)
                }
            }
            #endif
            .navigationDestination(isPresented: $navigateToChat) {
                ChatView(viewModel: viewModel)
            }
        }
    }

    private func currentMonthKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }
}

// MARK: - Milestone Celebration
private struct MilestoneCelebrationOverlay: View {
    let streakCount: Int
    var onDone: () -> Void

    @State private var opacity: Double = 0
    @State private var scale: CGFloat = 0.8

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(
                        LinearGradient(
                            colors: StreakService.FlameTier.forStreak(streakCount).colors,
                            startPoint: .bottom, endPoint: .top
                        )
                    )
                    .shadow(color: .orange.opacity(0.5), radius: 12)

                Text("\(streakCount) days")
                    .font(.system(size: 20, weight: .light, design: .monospaced))
                    .kerning(2)
                    .foregroundColor(.white.opacity(0.85))

                Text("still here. unfortunate for both of us.")
                    .font(.system(size: 11, weight: .light, design: .monospaced))
                    .foregroundColor(.white.opacity(0.4))
            }
            .scaleEffect(scale)
            .opacity(opacity)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                opacity = 1
                scale   = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                withAnimation(.easeOut(duration: 0.3)) {
                    opacity = 0
                    scale   = 0.9
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    onDone()
                }
            }
        }
    }
}

extension Notification.Name {
    static let voiceError = Notification.Name("voiceError")
    #if DEBUG
    static let onyxDebugInjectRequested = Notification.Name("onyxDebugInjectRequested")
    static let onyxDebugTriggerSpeech = Notification.Name("onyxDebugTriggerSpeech")
    #endif
}

/*
import SwiftUI
import FirebaseFirestore
import FirebaseAuth

// MARK: - Home View
struct HomeView: View {
    @StateObject private var viewModel: ChatViewModel
    // Direct subscription to the SAME VoiceOutputManager instance
    // living inside viewModel — previously only accessed indirectly as
    // viewModel.voiceOutput, which is a @Published REFERENCE on
    // ChatViewModel. SwiftUI only re-renders when that reference
    // itself is reassigned (never happens after init), not when a
    // property INSIDE the referenced object changes. isVolumeZero was
    // updating correctly internally, but nothing told HomeView to
    // re-check it unless something else also happened to trigger a
    // render at the same moment. This gives HomeView its own genuine
    // subscription to voiceOutput's own @Published changes directly.
    @ObservedObject private var voiceOutput: VoiceOutputManager
    @EnvironmentObject var authViewModel: AuthViewModel
    @EnvironmentObject var settings: UserSettings
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let vm = ChatViewModel()
        _viewModel = StateObject(wrappedValue: vm)
        _voiceOutput = ObservedObject(wrappedValue: vm.voiceOutput)
    }

    private let proactiveService = ProactiveMessageService()
    private let conversationService = ConversationService()
    private let memoryConsolidationService = MemoryConsolidationService()

    @State private var bannerMessage: String?
    @State private var bannerToken: UUID?

    // Separate from the timed banner above — this one persists exactly
    // as long as BOTH conditions hold (volume at zero AND Onyx still
    // speaking), no fixed timer, disappearing the instant either
    // condition changes rather than after some arbitrary duration.
    @State private var volumeZeroBannerText: String?

    private var showVolumeZeroBanner: Bool {
        viewModel.voiceOutput.isVolumeZero && viewModel.isSpeaking
    }

    @State private var navigateToChat = false

    @State private var showStreakDetail = false
    @State private var milestoneToShow: Int? = nil
    @State private var appActiveSince: Date? = nil

    // Defense-in-depth against the same overlapping-.active-transition
    // issue fixed at its source in AuthViewModel.checkAndUpdateStreak —
    // this guards the notification-reaction/greeting/daydream chain
    // specifically, so it too can't run twice concurrently if iOS fires
    // .active more than once in quick succession.
    @State private var isProcessingActiveReconciliation = false

    // Set when the user opens the app by tapping the proactive
    // notification specifically (NotificationDelegate passes the
    // notification's own body text as the payload) — distinguishes
    // "opened via that specific notification" from any other app open,
    // so Onyx can react to having gotten their attention instead of
    // just repeating the same text a second time.
    @State private var openedViaNotificationTapText: String? = nil

    func showBanner(_ text: String) {
        let token = UUID()
        bannerToken = token

        withAnimation(.spring(response: 0.4, dampingFraction: 0.8, blendDuration: 0)) {
            bannerMessage = text
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard bannerToken == token else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                bannerMessage = nil
            }
        }
    }

    // MARK: - Proactive message + screen time lifecycle
    private func handleScenePhaseChange(_ phase: ScenePhase) {
        guard let uid = authViewModel.userSession?.uid else { return }

        switch phase {
        case .background:
            if let since = appActiveSince {
                let elapsed = Int(Date().timeIntervalSince(since))
                Task { await conversationService.recordScreenTime(seconds: elapsed, uid: uid) }
            }
            appActiveSince = nil

            guard settings.notifyDaily else { return }
            Task {
                await proactiveService.handleAppBackgrounded(uid: uid)
            }

        case .active:
            appActiveSince = Date()

            Task {
                await authViewModel.checkAndUpdateStreak()
                // Keeps viewModel's own copy in sync too — previously
                // only set once in onAppear, which meant Onyx's
                // conversational awareness of the streak count could
                // freeze at its initial value if the app stayed running
                // across multiple days without a full relaunch.
                viewModel.streakCount = authViewModel.streakCount

                if let milestone = authViewModel.justHitMilestone {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    withAnimation { milestoneToShow = milestone }
                }

                // Grace-period acknowledgment — Onyx comments on it in
                // character rather than silently protecting the streak
                // with no acknowledgment at all.
                if authViewModel.gracePeriodJustUsed {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    viewModel.injectProactiveMessage(OnyxProactiveLines.randomGraceUsed())
                    authViewModel.gracePeriodJustUsed = false
                }

                // MOVED from .onAppear — that hook only fires once when
                // HomeView is first inserted into the hierarchy, not on
                // every return from background. That meant if someone
                // messaged Onyx mid-session (without a full app
                // relaunch), this never got a chance to re-evaluate and
                // correctly cancel an already-scheduled reminder, even
                // with the hasMessagedToday fix in place — the fix
                // itself was correct, but it was only ever being
                // called once per cold launch. Living here instead
                // means it re-checks every single time the app comes
                // to the foreground, the same reliability guarantee
                // already relied on for the other two proactive systems.
                let alreadyMessagedToday = await proactiveService.hasMessagedToday(uid: uid)

                if settings.notifyStreak, !alreadyMessagedToday, let nickname = authViewModel.currentUser?.onyxNickname {
                    let message = OnyxProactiveLines.randomStreakWarning()
                    await NotificationManager.shared.scheduleStreakReminder(
                        message: message,
                        onyxNickname: nickname
                    )
                } else {
                    NotificationManager.shared.cancelStreakReminder()
                }
            }

            Task {
                guard !isProcessingActiveReconciliation else { return }
                isProcessingActiveReconciliation = true
                defer { isProcessingActiveReconciliation = false }

                var didInjectSomething = false

                if settings.notifyDaily,
                   let pendingMessage = await proactiveService.handleAppForegrounded(uid: uid) {

                    try? await Task.sleep(nanoseconds: 400_000_000)

                    if let tappedText = openedViaNotificationTapText {
                        let reaction = await proactiveService.handleNotificationTapReaction(
                            originalText: tappedText,
                            uid: uid
                        )
                        viewModel.injectProactiveMessage(reaction)
                    } else {
                        viewModel.injectProactiveMessage(pendingMessage)
                    }
                    didInjectSomething = true
                } else {
                    NotificationManager.shared.cancelProactiveCheckIn()
                }

                openedViaNotificationTapText = nil

                // New-day greeting — checked FRESH, right here, right
                // now, rather than via a separately-managed flag with
                // its own timing (the earlier isNewDayForGreeting
                // approach had a real race: onAppear's synchronous
                // flag-setting wasn't guaranteed to beat scenePhase's
                // first .active transition on cold launch, which could
                // cause the greeting to silently never fire, or —
                // if .active fired twice in quick succession before the
                // flag was cleared — to fire late, after a real
                // conversation had already happened). A single fresh
                // Firestore check at the moment of use has no such window.
                var didGreet = false
                if !didInjectSomething {
                    let shouldGreet = await proactiveService.shouldShowNewDayGreeting(uid: uid)
                    if shouldGreet {
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        if let greeting = await proactiveService.generateNewDayGreeting(uid: uid) {
                            // Recorded BEFORE injecting into chat — as
                            // early as possible, to minimize the window
                            // where an overlapping check could still
                            // read "not yet greeted" and duplicate this.
                            await proactiveService.recordGreetingSentToday(uid: uid)
                            viewModel.injectProactiveMessage(greeting)
                            didGreet = true
                        }
                    }
                }

                // Daydream — lowest priority in this chain, only gets a
                // chance if NEITHER a notification reaction NOR a
                // greeting already happened this open. Previously ran
                // on a continuous background schedule that couldn't
                // distinguish "genuinely away" from a brief pause mid-
                // conversation, which is why it sometimes fired at
                // jarring moments. Now it's a single, once-per-open
                // check, mutually exclusive with the other two things
                // that can happen right when the app opens.
                if !didInjectSomething && !didGreet {
                    if Double.random(in: 0...1) < 0.12 {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        NotificationCenter.default.post(name: .onyxTriggerDaydream, object: nil)
                    }
                }

                try? await Firestore.firestore()
                    .collection("users").document(uid)
                    .updateData(["last_opened_at": Timestamp(date: Date())])
            }

            Task {
                let didRun = await memoryConsolidationService.checkAndRunIfDue(uid: uid)
                if didRun {
                    await viewModel.refreshMemories()
                }
            }

        default:
            break
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color.onyxBG.ignoresSafeArea()

                VStack(spacing: 0) {
                    HomeTopBar(
                        onStreakTap: {
                            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                                showStreakDetail = true
                            }
                        }
                    )
                    Spacer()
                    CharacterStage(viewModel: viewModel)
                    Spacer()
                    HomeBottomControls(viewModel: viewModel)
                }
                .padding(.top, 8)

                if let message = bannerMessage {
                    TopBanner(text: message)
                        .padding(.top, 85)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity
                            )
                        )
                        .zIndex(999)
                        .frame(maxWidth: .infinity)
                }

                if showVolumeZeroBanner, let text = volumeZeroBannerText {
                    TopBanner(text: text)
                        .padding(.top, 85)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity
                            )
                        )
                        .zIndex(998)
                        .frame(maxWidth: .infinity)
                }

                if showStreakDetail {
                    StreakDetailCard(
                        activeDays: authViewModel.currentUser?.activeDays ?? [],
                        monthlyStat: authViewModel.currentUser?.monthlyStats[currentMonthKey()] ?? .empty,
                        longestStreak: authViewModel.currentUser?.longestStreak ?? 0,
                        onDismiss: { showStreakDetail = false }
                    )
                    .zIndex(1000)
                    .transition(.opacity)
                }

                if let milestone = milestoneToShow {
                    MilestoneCelebrationOverlay(streakCount: milestone) {
                        milestoneToShow = nil
                        authViewModel.justHitMilestone = nil
                    }
                    .zIndex(1001)
                    .transition(.opacity)
                }
            }
            .navigationBarHidden(true)
            .preferredColorScheme(.dark)
            .onAppear {
                if let uid = authViewModel.userSession?.uid {
                    viewModel.setupSession(uid: uid)
                    Task { await viewModel.refreshMemories() }
                }

                viewModel.userName = settings.displayName
                viewModel.streakCount = authViewModel.currentUser?.streakCount ?? 0
                viewModel.hasSentFirstMessage = authViewModel.currentUser?.hasSentFirstMessage ?? true
                appActiveSince = Date()
            }
            .onReceive(NotificationCenter.default.publisher(for: .voiceError)) { notification in
                if let message = notification.object as? String {
                    showBanner(message)
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                handleScenePhaseChange(newPhase)
            }
            .onChange(of: showVolumeZeroBanner) { _, isShowing in
                // Captured once, right when the condition first becomes
                // true, rather than re-randomizing on every render while
                // it stays true — a stable line for the whole duration.
                if isShowing {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        volumeZeroBannerText = OnyxVolumeLines.random()
                    }
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        volumeZeroBannerText = nil
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .onyxNotificationTapped)) { notification in
                navigateToChat = true
                openedViaNotificationTapText = notification.object as? String
            }
            .onReceive(NotificationCenter.default.publisher(for: .onyxVoiceEditRequested)) { notification in
                if let transcript = notification.object as? String {
                    viewModel.pendingVoiceTranscript = transcript
                    navigateToChat = true
                }
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .onyxDebugInjectRequested)) { notification in
                if let message = notification.object as? String {
                    viewModel.injectProactiveMessage(message)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .onyxDebugTriggerSpeech)) { notification in
                if let text = notification.object as? String {
                    viewModel.debugTriggerSpeech(text)
                }
            }
            #endif
            .navigationDestination(isPresented: $navigateToChat) {
                ChatView(viewModel: viewModel)
            }
        }
    }

    private func currentMonthKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }
}

// MARK: - Milestone Celebration
private struct MilestoneCelebrationOverlay: View {
    let streakCount: Int
    var onDone: () -> Void

    @State private var opacity: Double = 0
    @State private var scale: CGFloat = 0.8

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(
                        LinearGradient(
                            colors: StreakService.FlameTier.forStreak(streakCount).colors,
                            startPoint: .bottom, endPoint: .top
                        )
                    )
                    .shadow(color: .orange.opacity(0.5), radius: 12)

                Text("\(streakCount) days")
                    .font(.system(size: 20, weight: .light, design: .monospaced))
                    .kerning(2)
                    .foregroundColor(.white.opacity(0.85))

                Text("still here. unfortunate for both of us.")
                    .font(.system(size: 11, weight: .light, design: .monospaced))
                    .foregroundColor(.white.opacity(0.4))
            }
            .scaleEffect(scale)
            .opacity(opacity)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                opacity = 1
                scale   = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                withAnimation(.easeOut(duration: 0.3)) {
                    opacity = 0
                    scale   = 0.9
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    onDone()
                }
            }
        }
    }
}

extension Notification.Name {
    static let voiceError = Notification.Name("voiceError")
    #if DEBUG
    static let onyxDebugInjectRequested = Notification.Name("onyxDebugInjectRequested")
    static let onyxDebugTriggerSpeech = Notification.Name("onyxDebugTriggerSpeech")
    #endif
}
*/

/*
import SwiftUI
import FirebaseFirestore
import FirebaseAuth

// MARK: - Home View
struct HomeView: View {
    @StateObject private var viewModel: ChatViewModel
    // Direct subscription to the SAME VoiceOutputManager instance
    // living inside viewModel — previously only accessed indirectly as
    // viewModel.voiceOutput, which is a @Published REFERENCE on
    // ChatViewModel. SwiftUI only re-renders when that reference
    // itself is reassigned (never happens after init), not when a
    // property INSIDE the referenced object changes. isVolumeZero was
    // updating correctly internally, but nothing told HomeView to
    // re-check it unless something else also happened to trigger a
    // render at the same moment. This gives HomeView its own genuine
    // subscription to voiceOutput's own @Published changes directly.
    @ObservedObject private var voiceOutput: VoiceOutputManager
    @EnvironmentObject var authViewModel: AuthViewModel
    @EnvironmentObject var settings: UserSettings
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let vm = ChatViewModel()
        _viewModel = StateObject(wrappedValue: vm)
        _voiceOutput = ObservedObject(wrappedValue: vm.voiceOutput)
    }

    private let proactiveService = ProactiveMessageService()
    private let conversationService = ConversationService()
    private let memoryConsolidationService = MemoryConsolidationService()

    @State private var bannerMessage: String?
    @State private var bannerToken: UUID?

    // Separate from the timed banner above — this one persists exactly
    // as long as BOTH conditions hold (volume at zero AND Onyx still
    // speaking), no fixed timer, disappearing the instant either
    // condition changes rather than after some arbitrary duration.
    @State private var volumeZeroBannerText: String?

    private var showVolumeZeroBanner: Bool {
        viewModel.voiceOutput.isVolumeZero && viewModel.isSpeaking
    }

    @State private var navigateToChat = false

    @State private var showStreakDetail = false
    @State private var milestoneToShow: Int? = nil
    @State private var appActiveSince: Date? = nil

    // Defense-in-depth against the same overlapping-.active-transition
    // issue fixed at its source in AuthViewModel.checkAndUpdateStreak —
    // this guards the notification-reaction/greeting/daydream chain
    // specifically, so it too can't run twice concurrently if iOS fires
    // .active more than once in quick succession.
    @State private var isProcessingActiveReconciliation = false

    // Set when the user opens the app by tapping the proactive
    // notification specifically (NotificationDelegate passes the
    // notification's own body text as the payload) — distinguishes
    // "opened via that specific notification" from any other app open,
    // so Onyx can react to having gotten their attention instead of
    // just repeating the same text a second time.
    @State private var openedViaNotificationTapText: String? = nil

    func showBanner(_ text: String) {
        let token = UUID()
        bannerToken = token

        withAnimation(.spring(response: 0.4, dampingFraction: 0.8, blendDuration: 0)) {
            bannerMessage = text
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard bannerToken == token else { return }
            withAnimation(.easeInOut(duration: 0.25)) {
                bannerMessage = nil
            }
        }
    }

    // MARK: - Proactive message + screen time lifecycle
    private func handleScenePhaseChange(_ phase: ScenePhase) {
        guard let uid = authViewModel.userSession?.uid else { return }

        switch phase {
        case .background:
            if let since = appActiveSince {
                let elapsed = Int(Date().timeIntervalSince(since))
                Task { await conversationService.recordScreenTime(seconds: elapsed, uid: uid) }
            }
            appActiveSince = nil

            guard settings.notifyDaily else { return }
            Task {
                await proactiveService.handleAppBackgrounded(uid: uid)
            }

        case .active:
            appActiveSince = Date()

            Task {
                await authViewModel.checkAndUpdateStreak()
                // Keeps viewModel's own copy in sync too — previously
                // only set once in onAppear, which meant Onyx's
                // conversational awareness of the streak count could
                // freeze at its initial value if the app stayed running
                // across multiple days without a full relaunch.
                viewModel.streakCount = authViewModel.streakCount

                if let milestone = authViewModel.justHitMilestone {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                    withAnimation { milestoneToShow = milestone }
                }

                // Grace-period acknowledgment — Onyx comments on it in
                // character rather than silently protecting the streak
                // with no acknowledgment at all.
                if authViewModel.gracePeriodJustUsed {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    viewModel.injectProactiveMessage(OnyxProactiveLines.randomGraceUsed())
                    authViewModel.gracePeriodJustUsed = false
                }

                // MOVED from .onAppear — that hook only fires once when
                // HomeView is first inserted into the hierarchy, not on
                // every return from background. That meant if someone
                // messaged Onyx mid-session (without a full app
                // relaunch), this never got a chance to re-evaluate and
                // correctly cancel an already-scheduled reminder, even
                // with the hasMessagedToday fix in place — the fix
                // itself was correct, but it was only ever being
                // called once per cold launch. Living here instead
                // means it re-checks every single time the app comes
                // to the foreground, the same reliability guarantee
                // already relied on for the other two proactive systems.
                let alreadyMessagedToday = await proactiveService.hasMessagedToday(uid: uid)

                if settings.notifyStreak, !alreadyMessagedToday, let nickname = authViewModel.currentUser?.onyxNickname {
                    let message = OnyxProactiveLines.randomStreakWarning()
                    await NotificationManager.shared.scheduleStreakReminder(
                        message: message,
                        onyxNickname: nickname
                    )
                } else {
                    NotificationManager.shared.cancelStreakReminder()
                }
            }

            Task {
                guard !isProcessingActiveReconciliation else { return }
                isProcessingActiveReconciliation = true
                defer { isProcessingActiveReconciliation = false }

                var didInjectSomething = false

                if settings.notifyDaily,
                   let pendingMessage = await proactiveService.handleAppForegrounded(uid: uid) {

                    try? await Task.sleep(nanoseconds: 400_000_000)

                    if let tappedText = openedViaNotificationTapText {
                        let reaction = await proactiveService.handleNotificationTapReaction(
                            originalText: tappedText,
                            uid: uid
                        )
                        viewModel.injectProactiveMessage(reaction)
                    } else {
                        viewModel.injectProactiveMessage(pendingMessage)
                    }
                    didInjectSomething = true
                } else {
                    NotificationManager.shared.cancelProactiveCheckIn()
                }

                openedViaNotificationTapText = nil

                // New-day greeting — checked FRESH, right here, right
                // now, rather than via a separately-managed flag with
                // its own timing (the earlier isNewDayForGreeting
                // approach had a real race: onAppear's synchronous
                // flag-setting wasn't guaranteed to beat scenePhase's
                // first .active transition on cold launch, which could
                // cause the greeting to silently never fire, or —
                // if .active fired twice in quick succession before the
                // flag was cleared — to fire late, after a real
                // conversation had already happened). A single fresh
                // Firestore check at the moment of use has no such window.
                var didGreet = false
                if !didInjectSomething {
                    let shouldGreet = await proactiveService.shouldShowNewDayGreeting(uid: uid)
                    if shouldGreet {
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        if let greeting = await proactiveService.generateNewDayGreeting(uid: uid) {
                            // Recorded BEFORE injecting into chat — as
                            // early as possible, to minimize the window
                            // where an overlapping check could still
                            // read "not yet greeted" and duplicate this.
                            await proactiveService.recordGreetingSentToday(uid: uid)
                            viewModel.injectProactiveMessage(greeting)
                            didGreet = true
                        }
                    }
                }

                // Daydream — lowest priority in this chain, only gets a
                // chance if NEITHER a notification reaction NOR a
                // greeting already happened this open. Previously ran
                // on a continuous background schedule that couldn't
                // distinguish "genuinely away" from a brief pause mid-
                // conversation, which is why it sometimes fired at
                // jarring moments. Now it's a single, once-per-open
                // check, mutually exclusive with the other two things
                // that can happen right when the app opens.
                if !didInjectSomething && !didGreet {
                    if Double.random(in: 0...1) < 0.12 {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        NotificationCenter.default.post(name: .onyxTriggerDaydream, object: nil)
                    }
                }

                try? await Firestore.firestore()
                    .collection("users").document(uid)
                    .updateData(["last_opened_at": Timestamp(date: Date())])
            }

            Task {
                let didRun = await memoryConsolidationService.checkAndRunIfDue(uid: uid)
                if didRun {
                    await viewModel.refreshMemories()
                }
            }

        default:
            break
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color.onyxBG.ignoresSafeArea()

                VStack(spacing: 0) {
                    HomeTopBar(
                        onStreakTap: {
                            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                                showStreakDetail = true
                            }
                        }
                    )
                    Spacer()
                    CharacterStage(viewModel: viewModel)
                    Spacer()
                    HomeBottomControls(viewModel: viewModel)
                }
                .padding(.top, 8)

                if let message = bannerMessage {
                    TopBanner(text: message)
                        .padding(.top, 85)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity
                            )
                        )
                        .zIndex(999)
                        .frame(maxWidth: .infinity)
                }

                if showVolumeZeroBanner, let text = volumeZeroBannerText {
                    TopBanner(text: text)
                        .padding(.top, 85)
                        .transition(
                            .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity),
                                removal: .opacity
                            )
                        )
                        .zIndex(998)
                        .frame(maxWidth: .infinity)
                }

                if showStreakDetail {
                    StreakDetailCard(
                        activeDays: authViewModel.currentUser?.activeDays ?? [],
                        monthlyStat: authViewModel.currentUser?.monthlyStats[currentMonthKey()] ?? .empty,
                        longestStreak: authViewModel.currentUser?.longestStreak ?? 0,
                        onDismiss: { showStreakDetail = false }
                    )
                    .zIndex(1000)
                    .transition(.opacity)
                }

                if let milestone = milestoneToShow {
                    MilestoneCelebrationOverlay(streakCount: milestone) {
                        milestoneToShow = nil
                        authViewModel.justHitMilestone = nil
                    }
                    .zIndex(1001)
                    .transition(.opacity)
                }
            }
            .navigationBarHidden(true)
            .preferredColorScheme(.dark)
            .onAppear {
                if let uid = authViewModel.userSession?.uid {
                    viewModel.setupSession(uid: uid)
                    Task { await viewModel.refreshMemories() }
                }

                viewModel.userName = settings.displayName
                viewModel.streakCount = authViewModel.currentUser?.streakCount ?? 0
                viewModel.hasSentFirstMessage = authViewModel.currentUser?.hasSentFirstMessage ?? true
                appActiveSince = Date()
            }
            .onReceive(NotificationCenter.default.publisher(for: .voiceError)) { notification in
                if let message = notification.object as? String {
                    showBanner(message)
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                handleScenePhaseChange(newPhase)
            }
            .onChange(of: showVolumeZeroBanner) { _, isShowing in
                // Captured once, right when the condition first becomes
                // true, rather than re-randomizing on every render while
                // it stays true — a stable line for the whole duration.
                if isShowing {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        volumeZeroBannerText = OnyxVolumeLines.random()
                    }
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        volumeZeroBannerText = nil
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .onyxNotificationTapped)) { notification in
                navigateToChat = true
                openedViaNotificationTapText = notification.object as? String
            }
            .onReceive(NotificationCenter.default.publisher(for: .onyxVoiceEditRequested)) { notification in
                if let transcript = notification.object as? String {
                    viewModel.pendingVoiceTranscript = transcript
                    navigateToChat = true
                }
            }
            #if DEBUG
            .onReceive(NotificationCenter.default.publisher(for: .onyxDebugInjectRequested)) { notification in
                if let message = notification.object as? String {
                    viewModel.injectProactiveMessage(message)
                }
            }
            #endif
            .navigationDestination(isPresented: $navigateToChat) {
                ChatView(viewModel: viewModel)
            }
        }
    }

    private func currentMonthKey() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }
}

// MARK: - Milestone Celebration
private struct MilestoneCelebrationOverlay: View {
    let streakCount: Int
    var onDone: () -> Void

    @State private var opacity: Double = 0
    @State private var scale: CGFloat = 0.8

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(
                        LinearGradient(
                            colors: StreakService.FlameTier.forStreak(streakCount).colors,
                            startPoint: .bottom, endPoint: .top
                        )
                    )
                    .shadow(color: .orange.opacity(0.5), radius: 12)

                Text("\(streakCount) days")
                    .font(.system(size: 20, weight: .light, design: .monospaced))
                    .kerning(2)
                    .foregroundColor(.white.opacity(0.85))

                Text("still here. unfortunate for both of us.")
                    .font(.system(size: 11, weight: .light, design: .monospaced))
                    .foregroundColor(.white.opacity(0.4))
            }
            .scaleEffect(scale)
            .opacity(opacity)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                opacity = 1
                scale   = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                withAnimation(.easeOut(duration: 0.3)) {
                    opacity = 0
                    scale   = 0.9
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    onDone()
                }
            }
        }
    }
}

extension Notification.Name {
    static let voiceError = Notification.Name("voiceError")
    #if DEBUG
    static let onyxDebugInjectRequested = Notification.Name("onyxDebugInjectRequested")
    #endif
}
*/
