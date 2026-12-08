//
//  SettingsView.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI
import UIKit
import SuperwallKit
import UserNotifications
import FirebaseFirestore
import FirebaseAuth
import FirebaseFunctions

// MARK: - Settings View
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var authViewModel: AuthViewModel
    @EnvironmentObject var settings: UserSettings

    @State private var isEditingNickname = false

    var body: some View {
        ZStack(alignment: .top) {
            Color.onyxBG.ignoresSafeArea()

            // FIXED — ScrollView now extends full-height, with
            // SettingsNavBar overlaid on top rather than stacked
            // sequentially before it. Previously the nav bar sat in a
            // separate slot above the scroll content, so nothing ever
            // actually passed behind its blur material — blurring a
            // flat, uniform background just produces the same flat
            // color, which is why it read as plain grey instead of a
            // genuine frosted effect. Now real content scrolls visibly
            // behind it.
            ScrollView(showsIndicators: false) {
                VStack(spacing: 28) {
                    // Reserves space so content doesn't start hidden
                    // underneath the nav bar before any scrolling happens.
                    Color.clear.frame(height: 84)

                    AccountSection(
                        nickname:    $settings.nickname,
                        isEditing:   $isEditingNickname,
                        onNicknameSave: { newNickname in
                            settings.nickname = newNickname
                            Task {
                                await authViewModel.updateOnyxNickname(newNickname)
                            }
                        },
                        onSignOut: {
                            authViewModel.signOut()
                        }
                    )
                    SubscriptionSection()
                    NotificationsSection(
                        notifyDaily:  $settings.notifyDaily,
                        notifyStreak: $settings.notifyStreak
                    )
                    SupportSection()

                    #if DEBUG
                    DebugProactiveSection()
                    #endif
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 60)
            }

            SettingsNavBar(dismiss: dismiss, title: "Settings")
        }
        .navigationBarHidden(true)
        .preferredColorScheme(.dark)
        .swipeBackEnabled()
    }
}

// MARK: - Account Section
private struct AccountSection: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @Binding var nickname:  String
    @Binding var isEditing: Bool
    var onNicknameSave: (String) -> Void = { _ in }
    var onSignOut:      () -> Void       = {}

    var body: some View {
        VStack(spacing: 10) {
            SectionHeader(title: "Account")

            SettingsCard {
                NavigationLink(destination: ProfileView()) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.07))
                                .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 1))
                            Image(systemName: "person.fill")
                                .font(.system(size: 16))
                                .foregroundColor(Color.white.opacity(0.25))
                        }
                        .frame(width: 42, height: 42)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Profile")
                                .font(.system(size: 13, weight: .light, design: .monospaced))
                                .foregroundColor(Color.white.opacity(0.75))
                            Text("Manage your account")
                                .font(.system(size: 10, weight: .light, design: .monospaced))
                                .foregroundColor(Color.onyxMuted)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .light))
                            .foregroundColor(Color.white.opacity(0.2))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }

                RowDivider()

                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.06))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        Text("Onyx")
                            .font(.custom("Georgia", size: 11))
                            .foregroundColor(Color.white.opacity(0.3))
                    }
                    .frame(width: 42, height: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Character Nickname")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                        Text("What you call Onyx")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                    }

                    Spacer()

                    if isEditing {
                        TextField("", text: $nickname)
                            .font(.system(size: 12, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                            .onSubmit {
                                isEditing = false
                                onNicknameSave(nickname)
                            }
                    } else {
                        Button {
                            isEditing = true
                        } label: {
                            HStack(spacing: 4) {
                                Text(nickname)
                                    .font(.system(size: 12, weight: .light, design: .monospaced))
                                    .foregroundColor(Color.white.opacity(0.35))
                                Image(systemName: "pencil")
                                    .font(.system(size: 10, weight: .light))
                                    .foregroundColor(Color.white.opacity(0.2))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                RowDivider()

                Button(action: onSignOut) {
                    HStack {
                        Text("Sign Out")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.4))
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }
        }
    }
}

// MARK: - Subscription Section
struct SubscriptionSection: View {
    @State private var isSubscribed  = false
    @State private var isCheckingStatus = true

    var body: some View {
        VStack(spacing: 10) {
            SectionHeader(title: "Subscription")

            SettingsCard {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.06))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        Image(systemName: "sparkle")
                            .font(.system(size: 14, weight: .ultraLight))
                            .foregroundColor(Color.white.opacity(0.4))
                    }
                    .frame(width: 42, height: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Current Plan")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                        Text(isSubscribed ? "Onyx Premium" : "Free")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                    }

                    Spacer()

                    if isSubscribed {
                        Button {
                            if let url = URL(string: "itms-apps://apps.apple.com/account/subscriptions") {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Text("Manage")
                                .font(.system(size: 9, weight: .light, design: .monospaced))
                                .kerning(1.5)
                                .foregroundColor(Color.white.opacity(0.6))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.07))
                                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.15), lineWidth: 1))
                                .cornerRadius(20)
                        }
                    } else {
                        Button {
                            Superwall.shared.register(placement: "settings_upgrade")
                        } label: {
                            Text("Upgrade")
                                .font(.system(size: 9, weight: .light, design: .monospaced))
                                .kerning(1.5)
                                .foregroundColor(Color.white.opacity(0.6))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.07))
                                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.15), lineWidth: 1))
                                .cornerRadius(20)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                RowDivider()

                HStack(spacing: 14) {
                    Image(systemName: isSubscribed ? "infinity" : "message")
                        .font(.system(size: 13, weight: .ultraLight))
                        .foregroundColor(isSubscribed ? Color(hex: "#7CFF8A").opacity(0.7) : Color.white.opacity(0.3))
                        .frame(width: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(isSubscribed ? "Unlimited messages" : "15 messages a day")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                        Text(isSubscribed ? "No daily limit" : "Resets every day at midnight")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                    }

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                RowDivider()

                HStack(spacing: 14) {
                    Image(systemName: "waveform")
                        .font(.system(size: 13, weight: .ultraLight))
                        .foregroundColor(isSubscribed ? Color(hex: "#7CFF8A").opacity(0.7) : Color.white.opacity(0.3))
                        .frame(width: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Richer voice")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                        Text(isSubscribed ? "Onyx's best voice, unlocked" : "Upgrade for a richer voice")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                    }

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
        }
        .task {
            await refreshSubscriptionStatus()
        }
    }

    private func refreshSubscriptionStatus() async {
        if case .active(let entitlements) = Superwall.shared.subscriptionStatus,
           entitlements.contains(where: { $0.id == "pro" }) {
            isSubscribed = true
        } else {
            isSubscribed = false
        }
        isCheckingStatus = false
    }
}

// MARK: - Notifications Section
private struct NotificationsSection: View {
    @Binding var notifyDaily:  Bool
    @Binding var notifyStreak: Bool

    var body: some View {
        VStack(spacing: 10) {
            SectionHeader(title: "Notifications")

            SettingsCard {
                NotificationToggleRow(
                    icon:   "sun.horizon",
                    label:  "Daily Check-in",
                    detail: "Onyx's morning opener",
                    isOn:   $notifyDaily,
                    onToggleOff: {
                        NotificationManager.shared.cancelProactiveCheckIn()
                    }
                )
                RowDivider()
                NotificationToggleRow(
                    icon:   "flame",
                    label:  "Streak Reminders",
                    detail: "Before your streak breaks",
                    isOn:   $notifyStreak,
                    onToggleOff: {
                        NotificationManager.shared.cancelStreakReminder()
                    }
                )
            }
        }
    }
}

// MARK: - Notification Toggle Row
private struct NotificationToggleRow: View {
    let icon:   String
    let label:  String
    let detail: String
    @Binding var isOn: Bool
    // FIXED — previously, flipping this toggle only updated the stored
    // preference, never actually telling NotificationManager to cancel
    // anything already scheduled. That meant turning a reminder off
    // did nothing until the NEXT full app open reconciled state in
    // HomeView.onAppear — if a notification was already pending from
    // an earlier session, it fired anyway despite the toggle reading
    // "off," since nothing had told iOS to actually cancel it. Now
    // cancels immediately, right when the toggle flips off.
    var onToggleOff: () -> Void = {}

    @State private var showSettingsAlert = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .ultraLight))
                .foregroundColor(Color.white.opacity(0.3))
                .frame(width: 42)

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 13, weight: .light, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.75))
                Text(detail)
                    .font(.system(size: 10, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxMuted)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { isOn },
                set: { newValue in
                    Task {
                        if newValue {
                            let status = await NotificationManager.shared.authorizationStatus()
                            switch status {
                            case .authorized, .provisional:
                                isOn = true
                            case .notDetermined:
                                isOn = await NotificationManager.shared.requestPermission()
                            case .denied:
                                isOn = false
                                showSettingsAlert = true
                            default:
                                isOn = false
                            }
                        } else {
                            isOn = false
                            onToggleOff()
                        }
                    }
                }
            ))
            .labelsHidden()
            .tint(Color.white.opacity(0.5))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .alert("Onyx can't reach you", isPresented: $showSettingsAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Notifications are disabled. Go flip the switch in Settings. Apparently I can't do everything for you.")
        }
    }
}

// MARK: - Support Section
private struct SupportSection: View {
    private let mainPageURL = Bundle.main.object(forInfoDictionaryKey: "OnyxSupportURL") as? String ?? ""
    private let privacyURL = Bundle.main.object(forInfoDictionaryKey: "OnyxPrivacyURL") as? String ?? ""
    private let termsURL = Bundle.main.object(forInfoDictionaryKey: "OnyxTermsURL") as? String ?? ""

    var body: some View {
        VStack(spacing: 10) {
            if !mainPageURL.isEmpty && !privacyURL.isEmpty && !termsURL.isEmpty {
                SectionHeader(title: "Support")

                SettingsCard {
                    SupportLinkRow(
                        icon:   "questionmark.circle",
                        label:  "Contact Us",
                        detail: "Questions, feedback, or issues",
                        url:    mainPageURL
                    )
                    RowDivider()
                    SupportLinkRow(
                        icon:   "hand.raised",
                        label:  "Privacy Policy",
                        detail: "How your data is handled",
                        url:    privacyURL
                    )
                    RowDivider()
                    SupportLinkRow(
                        icon:   "doc.text",
                        label:  "Terms of Use",
                        detail: "Rules for using Onyx",
                        url:    termsURL
                    )
                }
            }
        }
    }
}

// MARK: - Support Link Row
private struct SupportLinkRow: View {
    let icon:   String
    let label:  String
    let detail: String
    let url:    String

    var body: some View {
        Button {
            guard let link = URL(string: url) else { return }
            UIApplication.shared.open(link)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .ultraLight))
                    .foregroundColor(Color.white.opacity(0.3))
                    .frame(width: 42)

                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 13, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.75))
                    Text(detail)
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .foregroundColor(Color.onyxMuted)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .light))
                    .foregroundColor(Color.white.opacity(0.3))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(AuthViewModel())
        .environmentObject(UserSettings())
}

#if DEBUG
// MARK: - Debug Proactive Testing (DEBUG builds only)
private struct DebugProactiveSection: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var isSimulating = false
    @State private var lastResult: String?
    @State private var customNotificationText = ""

    private let service = ProactiveMessageService()

    var body: some View {
        VStack(spacing: 10) {
            SectionHeader(title: "Debug — Proactive Messages")

            SettingsCard {
                Button {
                    simulate(hoursAgo: 26)
                } label: {
                    debugRow("Simulate 26h inactivity", subtitle: "Backdates the pending message only")
                }
                RowDivider()
                Button {
                    checkNow()
                } label: {
                    debugRow("Check foreground now", subtitle: "Runs the return-check immediately, no need to background the app")
                }
                RowDivider()
                Button {
                    checkAndInject()
                } label: {
                    debugRow("Check + inject into chat", subtitle: "Full test — actually adds the message to the conversation")
                }
                RowDivider()
                Button {
                    simulate(hoursAgo: 2)
                } label: {
                    debugRow("Simulate 2h inactivity", subtitle: "Should NOT trigger (below threshold)")
                }
                RowDivider()
                Button {
                    fireTestNotificationNow()
                } label: {
                    debugRow("Fire test notification (5s)", subtitle: "For screenshots — lock the phone right after tapping")
                }
                RowDivider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Custom notification text")
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .foregroundColor(Color.onyxMuted)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                    TextField("", text: $customNotificationText, prompt:
                        Text("e.g. good morning. brace yourself.")
                            .foregroundColor(Color.white.opacity(0.2))
                    )
                    .font(.system(size: 13, weight: .light, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                Button {
                    fireCustomNotification()
                } label: {
                    debugRow("Fire custom notification (5s)", subtitle: "For filming — uses exact text above, lock phone after tapping")
                }
                RowDivider()
                Button {
                    fillDemoStreakData()
                } label: {
                    debugRow("Fill demo streak data", subtitle: "For screenshots — realistic calendar, longest streak, vibe")
                }
                RowDivider()
                Button {
                    fakeNotableMoment()
                } label: {
                    debugRow("Fake a notable moment", subtitle: "Sets last_notable_text so callback generation can be tested in isolation")
                }
                RowDivider()
                Button {
                    forceConsolidateMemories()
                } label: {
                    debugRow("Force consolidate memories now", subtitle: "Bypasses the weekly interval — runs consolidateMemories immediately for testing")
                }
                RowDivider()
                Button {
                    NotificationCenter.default.post(name: .onyxTriggerDaydream, object: nil)
                    lastResult = "🌀 Daydream triggered — check the home screen character now"
                } label: {
                    debugRow("Trigger daydream now", subtitle: "Forces daydream immediately — this is now the same real trigger used at app-open, not a separate debug-only path")
                }
                RowDivider()
                Button {
                    NotificationCenter.default.post(
                        name: .onyxDebugTriggerSpeech,
                        object: "yeah, i'm talking. this is what that looks like."
                    )
                    lastResult = "🗣️ Speech triggered — go check HomeView, should be talking now"
                } label: {
                    debugRow("Trigger Onyx speaking now", subtitle: "For App Store screenshots — bypasses recording entirely, just plays voice output directly")
                }
                RowDivider()
                Button {
                    testNewDayGreeting()
                } label: {
                    debugRow("Test new-day greeting", subtitle: "Checks eligibility (dailyMessageDate) and generates the actual greeting text, without needing to wait for a real new day")
                }

                if let lastResult {
                    RowDivider()
                    Text(lastResult)
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.3))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
        }
    }

    private func debugRow(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.7))
            Text(subtitle)
                .font(.system(size: 10, weight: .light, design: .monospaced))
                .foregroundColor(Color.onyxMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func simulate(hoursAgo: Double) {
        guard
            let uid = authViewModel.userSession?.uid,
            !isSimulating
        else { return }

        isSimulating = true
        Task {
            await service.debugSimulateBackgroundedHoursAgo(hoursAgo, uid: uid)
            lastResult = "Backdated \(Int(hoursAgo))h ago. Tap 'Check foreground now' to test — do NOT actually background the real app first, that overwrites this."
            isSimulating = false
        }
    }

    private func fireTestNotificationNow() {
        let content = UNMutableNotificationContent()
        content.title = authViewModel.currentUser?.onyxNickname ?? "Onyx"
        content.body  = OnyxProactiveLines.random()
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let request = UNNotificationRequest(
            identifier: "onyx.screenshot.test",
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().add(request) { error in
            if error != nil {
                #if DEBUG
                print("⚠️ Test notification failed")
                #endif
            }
        }

        lastResult = "🔔 Firing in 5 seconds — lock the phone or press Home now"
    }

    private func fireCustomNotification() {
        let trimmed = customNotificationText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastResult = "⚠️ Type something in the custom text field first"
            return
        }

        let content = UNMutableNotificationContent()
        content.title = authViewModel.currentUser?.onyxNickname ?? "Onyx"
        content.body  = trimmed
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let request = UNNotificationRequest(
            identifier: "onyx.custom.test",
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().add(request) { error in
            if error != nil {
                #if DEBUG
                print("⚠️ Custom notification failed")
                #endif
            }
        }

        lastResult = "🔔 Firing custom notification in 5 seconds — lock the phone now"
    }

    private func fakeNotableMoment() {
        guard let uid = authViewModel.userSession?.uid, !isSimulating else { return }

        isSimulating = true
        Task {
            let fakeText = "bombed a job interview today and can't stop replaying it"
            do {
                try await Firestore.firestore().collection("users").document(uid).updateData([
                    "last_notable_text": fakeText,
                    "last_notable_at":   Timestamp(date: Date()),
                    "last_notable_used": false,
                ])
                lastResult = "✅ Fake notable moment set: \"\(fakeText)\". Now run 'Simulate 26h inactivity' then 'Check + inject into chat' — the injected message should reference this specifically, confirming the Cloud Function callback path works."
            } catch {
                lastResult = "⚠️ Failed: \(error.localizedDescription)"
            }
            isSimulating = false
        }
    }

    // MARK: - Force memory consolidation (bypasses weekly interval)
    // Calls consolidateMemories directly, the same way
    // MemoryConsolidationService does — but skips the "has 7 days
    // passed" check entirely, since that check exists purely to keep
    // production cost proportional to real engagement, not to protect
    // anything during testing. Requires at least 10 messages in the
    // last 14 days for the Cloud Function to actually do anything —
    // have a real conversation first if this returns 0 created/resolved.
    private func forceConsolidateMemories() {
        guard !isSimulating else { return }
        isSimulating = true

        Task {
            do {
                let result = try await Functions.functions()
                    .httpsCallable("consolidateMemories")
                    .call([:])

                if let data = result.data as? [String: Any] {
                    let created  = data["created"]  as? Int ?? 0
                    let resolved = data["resolved"] as? Int ?? 0
                    lastResult = "✅ Consolidation ran: \(created) new memories created, \(resolved) resolved. Open the memories card (brain icon in chat) to check."
                } else {
                    lastResult = "✅ Consolidation ran, but couldn't parse the result shape."
                }
            } catch {
                lastResult = "⚠️ Failed: \(error.localizedDescription)"
            }
            isSimulating = false
        }
    }

    private func fillDemoStreakData() {
        guard let uid = authViewModel.userSession?.uid else { return }

        let calendar = Calendar.current
        let now = Date()
        let dayOfMonth = calendar.component(.day, from: now)

        var activeDays: [String] = []
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")

        for day in 1...dayOfMonth {
            if day == 4 { continue }
            var comps = calendar.dateComponents([.year, .month], from: now)
            comps.day = day
            if let date = calendar.date(from: comps) {
                activeDays.append(formatter.string(from: date))
            }
        }

        let monthKey: String = {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM"
            f.locale = Locale(identifier: "en_US_POSIX")
            return f.string(from: now)
        }()

        let updates: [String: Any] = [
            "active_days":     activeDays,
            "longest_streak":  21,
            "streak_count":    dayOfMonth >= 4 ? dayOfMonth - 4 : dayOfMonth,
            "monthly_stats.\(monthKey).notable_count": 3,
            "monthly_stats.\(monthKey).messages": 87,
        ]

        Firestore.firestore().collection("users").document(uid).updateData(updates) { error in
            if let error {
                lastResult = "⚠️ Failed: \(error.localizedDescription)"
            } else {
                lastResult = "✅ Written to Firestore. Fully close and reopen the app (not just the card) — authViewModel.currentUser is cached locally and only refreshes on relaunch."
            }
        }
    }

    private func checkNow() {
        guard
            let uid = authViewModel.userSession?.uid,
            !isSimulating
        else { return }

        isSimulating = true
        Task {
            if let message = await service.handleAppForegrounded(uid: uid) {
                lastResult = "✅ Would inject: \"\(message)\""
            } else {
                lastResult = "❌ No message returned (either no pending message, or elapsed time below threshold)"
            }
            isSimulating = false
        }
    }

    // MARK: - Test new-day greeting
    // Tests BOTH halves of the fix together: the fresh eligibility
    // check (shouldShowNewDayGreeting, based on dailyMessageDate) and
    // the actual generation call — since a passing eligibility check
    // with a failing/empty generation would still mean nothing shows
    // up in the real app, this needs to verify the whole path, not
    // just the boolean.
    private func testNewDayGreeting() {
        guard let uid = authViewModel.userSession?.uid, !isSimulating else { return }

        isSimulating = true
        Task {
            let eligible = await service.shouldShowNewDayGreeting(uid: uid)

            if !eligible {
                lastResult = "ℹ️ Not eligible right now — dailyMessageDate already shows today, meaning a message has already been sent today. This is correct behavior if you've talked to Onyx today already, not a bug."
                isSimulating = false
                return
            }

            if let greeting = await service.generateNewDayGreeting(uid: uid) {
                lastResult = "✅ Eligible, and generated: \"\(greeting)\". In the real app this would inject as the first message on next open, as long as no pending notification message takes priority instead."
            } else {
                lastResult = "⚠️ Eligible, but generation returned nil — check the generateNewDayGreeting Cloud Function logs."
            }
            isSimulating = false
        }
    }

    private func checkAndInject() {
        guard
            let uid = authViewModel.userSession?.uid,
            !isSimulating
        else { return }

        isSimulating = true
        Task {
            if let message = await service.handleAppForegrounded(uid: uid) {
                NotificationCenter.default.post(
                    name: .onyxDebugInjectRequested,
                    object: message
                )
                lastResult = "✅ Injected — go check HomeView/ChatView"
            } else {
                lastResult = "❌ Nothing to inject (check timing/threshold)"
            }
            isSimulating = false
        }
    }
}
#endif

/*
import SwiftUI
import UIKit
import SuperwallKit
import UserNotifications
import FirebaseFirestore
import FirebaseAuth
import FirebaseFunctions

// MARK: - Settings View
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var authViewModel: AuthViewModel
    @EnvironmentObject var settings: UserSettings

    @State private var isEditingNickname = false

    var body: some View {
        ZStack(alignment: .top) {
            Color.onyxBG.ignoresSafeArea()

            // FIXED — ScrollView now extends full-height, with
            // SettingsNavBar overlaid on top rather than stacked
            // sequentially before it. Previously the nav bar sat in a
            // separate slot above the scroll content, so nothing ever
            // actually passed behind its blur material — blurring a
            // flat, uniform background just produces the same flat
            // color, which is why it read as plain grey instead of a
            // genuine frosted effect. Now real content scrolls visibly
            // behind it.
            ScrollView(showsIndicators: false) {
                VStack(spacing: 28) {
                    // Reserves space so content doesn't start hidden
                    // underneath the nav bar before any scrolling happens.
                    Color.clear.frame(height: 84)

                    AccountSection(
                        nickname:    $settings.nickname,
                        isEditing:   $isEditingNickname,
                        onNicknameSave: { newNickname in
                            settings.nickname = newNickname
                            Task {
                                await authViewModel.updateOnyxNickname(newNickname)
                            }
                        },
                        onSignOut: {
                            authViewModel.signOut()
                        }
                    )
                    SubscriptionSection()
                    NotificationsSection(
                        notifyDaily:  $settings.notifyDaily,
                        notifyStreak: $settings.notifyStreak
                    )
                    SupportSection()

                    #if DEBUG
                    DebugProactiveSection()
                    #endif
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 60)
            }

            SettingsNavBar(dismiss: dismiss, title: "Settings")
        }
        .navigationBarHidden(true)
        .preferredColorScheme(.dark)
        .swipeBackEnabled()
    }
}

// MARK: - Account Section
private struct AccountSection: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @Binding var nickname:  String
    @Binding var isEditing: Bool
    var onNicknameSave: (String) -> Void = { _ in }
    var onSignOut:      () -> Void       = {}

    var body: some View {
        VStack(spacing: 10) {
            SectionHeader(title: "Account")

            SettingsCard {
                NavigationLink(destination: ProfileView()) {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.07))
                                .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 1))
                            Image(systemName: "person.fill")
                                .font(.system(size: 16))
                                .foregroundColor(Color.white.opacity(0.25))
                        }
                        .frame(width: 42, height: 42)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Profile")
                                .font(.system(size: 13, weight: .light, design: .monospaced))
                                .foregroundColor(Color.white.opacity(0.75))
                            Text("Manage your account")
                                .font(.system(size: 10, weight: .light, design: .monospaced))
                                .foregroundColor(Color.onyxMuted)
                        }

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .light))
                            .foregroundColor(Color.white.opacity(0.2))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }

                RowDivider()

                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.06))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        Text("Onyx")
                            .font(.custom("Georgia", size: 11))
                            .foregroundColor(Color.white.opacity(0.3))
                    }
                    .frame(width: 42, height: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Character Nickname")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                        Text("What you call your Onyx")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                    }

                    Spacer()

                    if isEditing {
                        TextField("", text: $nickname)
                            .font(.system(size: 12, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                            .onSubmit {
                                isEditing = false
                                onNicknameSave(nickname)
                            }
                    } else {
                        Button {
                            isEditing = true
                        } label: {
                            HStack(spacing: 4) {
                                Text(nickname)
                                    .font(.system(size: 12, weight: .light, design: .monospaced))
                                    .foregroundColor(Color.white.opacity(0.35))
                                Image(systemName: "pencil")
                                    .font(.system(size: 10, weight: .light))
                                    .foregroundColor(Color.white.opacity(0.2))
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                RowDivider()

                Button(action: onSignOut) {
                    HStack {
                        Text("Sign Out")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.4))
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
            }
        }
    }
}

// MARK: - Subscription Section
struct SubscriptionSection: View {
    @State private var isSubscribed  = false
    @State private var isCheckingStatus = true

    var body: some View {
        VStack(spacing: 10) {
            SectionHeader(title: "Subscription")

            SettingsCard {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.06))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
                        Image(systemName: "sparkle")
                            .font(.system(size: 14, weight: .ultraLight))
                            .foregroundColor(Color.white.opacity(0.4))
                    }
                    .frame(width: 42, height: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Current Plan")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                        Text(isSubscribed ? "Onyx Premium" : "Free")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                    }

                    Spacer()

                    if isSubscribed {
                        Button {
                            if let url = URL(string: "itms-apps://apps.apple.com/account/subscriptions") {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Text("Manage")
                                .font(.system(size: 9, weight: .light, design: .monospaced))
                                .kerning(1.5)
                                .foregroundColor(Color.white.opacity(0.6))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.07))
                                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.15), lineWidth: 1))
                                .cornerRadius(20)
                        }
                    } else {
                        Button {
                            Superwall.shared.register(placement: "settings_upgrade")
                        } label: {
                            Text("Upgrade")
                                .font(.system(size: 9, weight: .light, design: .monospaced))
                                .kerning(1.5)
                                .foregroundColor(Color.white.opacity(0.6))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.07))
                                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.white.opacity(0.15), lineWidth: 1))
                                .cornerRadius(20)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                RowDivider()

                HStack(spacing: 14) {
                    Image(systemName: isSubscribed ? "infinity" : "message")
                        .font(.system(size: 13, weight: .ultraLight))
                        .foregroundColor(isSubscribed ? Color(hex: "#7CFF8A").opacity(0.7) : Color.white.opacity(0.3))
                        .frame(width: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(isSubscribed ? "Unlimited messages" : "15 messages a day")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                        Text(isSubscribed ? "No daily limit" : "Resets every day at midnight")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                    }

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                RowDivider()

                HStack(spacing: 14) {
                    Image(systemName: "waveform")
                        .font(.system(size: 13, weight: .ultraLight))
                        .foregroundColor(isSubscribed ? Color(hex: "#7CFF8A").opacity(0.7) : Color.white.opacity(0.3))
                        .frame(width: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Richer voice")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                        Text(isSubscribed ? "Onyx's best voice, unlocked" : "Upgrade for a richer voice")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                    }

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
        }
        .task {
            await refreshSubscriptionStatus()
        }
    }

    private func refreshSubscriptionStatus() async {
        if case .active(let entitlements) = Superwall.shared.subscriptionStatus,
           entitlements.contains(where: { $0.id == "pro" }) {
            isSubscribed = true
        } else {
            isSubscribed = false
        }
        isCheckingStatus = false
    }
}

// MARK: - Notifications Section
private struct NotificationsSection: View {
    @Binding var notifyDaily:  Bool
    @Binding var notifyStreak: Bool

    var body: some View {
        VStack(spacing: 10) {
            SectionHeader(title: "Notifications")

            SettingsCard {
                NotificationToggleRow(
                    icon:   "sun.horizon",
                    label:  "Daily Check-in",
                    detail: "Onyx's morning opener",
                    isOn:   $notifyDaily,
                    onToggleOff: {
                        NotificationManager.shared.cancelProactiveCheckIn()
                    }
                )
                RowDivider()
                NotificationToggleRow(
                    icon:   "flame",
                    label:  "Streak Reminders",
                    detail: "Before your streak breaks",
                    isOn:   $notifyStreak,
                    onToggleOff: {
                        NotificationManager.shared.cancelStreakReminder()
                    }
                )
            }
        }
    }
}

// MARK: - Notification Toggle Row
private struct NotificationToggleRow: View {
    let icon:   String
    let label:  String
    let detail: String
    @Binding var isOn: Bool
    // FIXED — previously, flipping this toggle only updated the stored
    // preference, never actually telling NotificationManager to cancel
    // anything already scheduled. That meant turning a reminder off
    // did nothing until the NEXT full app open reconciled state in
    // HomeView.onAppear — if a notification was already pending from
    // an earlier session, it fired anyway despite the toggle reading
    // "off," since nothing had told iOS to actually cancel it. Now
    // cancels immediately, right when the toggle flips off.
    var onToggleOff: () -> Void = {}

    @State private var showSettingsAlert = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .ultraLight))
                .foregroundColor(Color.white.opacity(0.3))
                .frame(width: 42)

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 13, weight: .light, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.75))
                Text(detail)
                    .font(.system(size: 10, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxMuted)
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { isOn },
                set: { newValue in
                    Task {
                        if newValue {
                            let status = await NotificationManager.shared.authorizationStatus()
                            switch status {
                            case .authorized, .provisional:
                                isOn = true
                            case .notDetermined:
                                isOn = await NotificationManager.shared.requestPermission()
                            case .denied:
                                isOn = false
                                showSettingsAlert = true
                            default:
                                isOn = false
                            }
                        } else {
                            isOn = false
                            onToggleOff()
                        }
                    }
                }
            ))
            .labelsHidden()
            .tint(Color.white.opacity(0.5))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .alert("Onyx can't reach you", isPresented: $showSettingsAlert) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Notifications are disabled. Go flip the switch in Settings. Apparently I can't do everything for you.")
        }
    }
}

// MARK: - Support Section
private struct SupportSection: View {
    private let mainPageURL = Bundle.main.object(forInfoDictionaryKey: "OnyxSupportURL") as? String ?? ""
    private let privacyURL = Bundle.main.object(forInfoDictionaryKey: "OnyxPrivacyURL") as? String ?? ""
    private let termsURL = Bundle.main.object(forInfoDictionaryKey: "OnyxTermsURL") as? String ?? ""

    var body: some View {
        VStack(spacing: 10) {
            if !mainPageURL.isEmpty && !privacyURL.isEmpty && !termsURL.isEmpty {
                SectionHeader(title: "Support")

                SettingsCard {
                    SupportLinkRow(
                        icon:   "questionmark.circle",
                        label:  "Contact Us",
                        detail: "Questions, feedback, or issues",
                        url:    mainPageURL
                    )
                    RowDivider()
                    SupportLinkRow(
                        icon:   "hand.raised",
                        label:  "Privacy Policy",
                        detail: "How your data is handled",
                        url:    privacyURL
                    )
                    RowDivider()
                    SupportLinkRow(
                        icon:   "doc.text",
                        label:  "Terms of Use",
                        detail: "Rules for using Onyx",
                        url:    termsURL
                    )
                }
            }
        }
    }
}

// MARK: - Support Link Row
private struct SupportLinkRow: View {
    let icon:   String
    let label:  String
    let detail: String
    let url:    String

    var body: some View {
        Button {
            guard let link = URL(string: url) else { return }
            UIApplication.shared.open(link)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .ultraLight))
                    .foregroundColor(Color.white.opacity(0.3))
                    .frame(width: 42)

                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.system(size: 13, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.75))
                    Text(detail)
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .foregroundColor(Color.onyxMuted)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .light))
                    .foregroundColor(Color.white.opacity(0.3))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(AuthViewModel())
        .environmentObject(UserSettings())
}

#if DEBUG
// MARK: - Debug Proactive Testing (DEBUG builds only)
private struct DebugProactiveSection: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @State private var isSimulating = false
    @State private var lastResult: String?
    @State private var customNotificationText = ""

    private let service = ProactiveMessageService()

    var body: some View {
        VStack(spacing: 10) {
            SectionHeader(title: "Debug — Proactive Messages")

            SettingsCard {
                Button {
                    simulate(hoursAgo: 26)
                } label: {
                    debugRow("Simulate 26h inactivity", subtitle: "Backdates the pending message only")
                }
                RowDivider()
                Button {
                    checkNow()
                } label: {
                    debugRow("Check foreground now", subtitle: "Runs the return-check immediately, no need to background the app")
                }
                RowDivider()
                Button {
                    checkAndInject()
                } label: {
                    debugRow("Check + inject into chat", subtitle: "Full test — actually adds the message to the conversation")
                }
                RowDivider()
                Button {
                    simulate(hoursAgo: 2)
                } label: {
                    debugRow("Simulate 2h inactivity", subtitle: "Should NOT trigger (below threshold)")
                }
                RowDivider()
                Button {
                    fireTestNotificationNow()
                } label: {
                    debugRow("Fire test notification (5s)", subtitle: "For screenshots — lock the phone right after tapping")
                }
                RowDivider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Custom notification text")
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .foregroundColor(Color.onyxMuted)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                    TextField("", text: $customNotificationText, prompt:
                        Text("e.g. good morning. brace yourself.")
                            .foregroundColor(Color.white.opacity(0.2))
                    )
                    .font(.system(size: 13, weight: .light, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                Button {
                    fireCustomNotification()
                } label: {
                    debugRow("Fire custom notification (5s)", subtitle: "For filming — uses exact text above, lock phone after tapping")
                }
                RowDivider()
                Button {
                    fillDemoStreakData()
                } label: {
                    debugRow("Fill demo streak data", subtitle: "For screenshots — realistic calendar, longest streak, vibe")
                }
                RowDivider()
                Button {
                    fakeNotableMoment()
                } label: {
                    debugRow("Fake a notable moment", subtitle: "Sets last_notable_text so callback generation can be tested in isolation")
                }
                RowDivider()
                Button {
                    forceConsolidateMemories()
                } label: {
                    debugRow("Force consolidate memories now", subtitle: "Bypasses the weekly interval — runs consolidateMemories immediately for testing")
                }
                RowDivider()
                Button {
                    NotificationCenter.default.post(name: .onyxTriggerDaydream, object: nil)
                    lastResult = "🌀 Daydream triggered — check the home screen character now"
                } label: {
                    debugRow("Trigger daydream now", subtitle: "Forces daydream immediately — this is now the same real trigger used at app-open, not a separate debug-only path")
                }
                RowDivider()
                Button {
                    testNewDayGreeting()
                } label: {
                    debugRow("Test new-day greeting", subtitle: "Checks eligibility (dailyMessageDate) and generates the actual greeting text, without needing to wait for a real new day")
                }

                if let lastResult {
                    RowDivider()
                    Text(lastResult)
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.3))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
        }
    }

    private func debugRow(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.7))
            Text(subtitle)
                .font(.system(size: 10, weight: .light, design: .monospaced))
                .foregroundColor(Color.onyxMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func simulate(hoursAgo: Double) {
        guard
            let uid = authViewModel.userSession?.uid,
            !isSimulating
        else { return }

        isSimulating = true
        Task {
            await service.debugSimulateBackgroundedHoursAgo(hoursAgo, uid: uid)
            lastResult = "Backdated \(Int(hoursAgo))h ago. Tap 'Check foreground now' to test — do NOT actually background the real app first, that overwrites this."
            isSimulating = false
        }
    }

    private func fireTestNotificationNow() {
        let content = UNMutableNotificationContent()
        content.title = authViewModel.currentUser?.onyxNickname ?? "Onyx"
        content.body  = OnyxProactiveLines.random()
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let request = UNNotificationRequest(
            identifier: "onyx.screenshot.test",
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().add(request) { error in
            if error != nil {
                #if DEBUG
                print("⚠️ Test notification failed")
                #endif
            }
        }

        lastResult = "🔔 Firing in 5 seconds — lock the phone or press Home now"
    }

    private func fireCustomNotification() {
        let trimmed = customNotificationText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            lastResult = "⚠️ Type something in the custom text field first"
            return
        }

        let content = UNMutableNotificationContent()
        content.title = authViewModel.currentUser?.onyxNickname ?? "Onyx"
        content.body  = trimmed
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        let request = UNNotificationRequest(
            identifier: "onyx.custom.test",
            content: content,
            trigger: trigger
        )

        UNUserNotificationCenter.current().add(request) { error in
            if error != nil {
                #if DEBUG
                print("⚠️ Custom notification failed")
                #endif
            }
        }

        lastResult = "🔔 Firing custom notification in 5 seconds — lock the phone now"
    }

    private func fakeNotableMoment() {
        guard let uid = authViewModel.userSession?.uid, !isSimulating else { return }

        isSimulating = true
        Task {
            let fakeText = "bombed a job interview today and can't stop replaying it"
            do {
                try await Firestore.firestore().collection("users").document(uid).updateData([
                    "last_notable_text": fakeText,
                    "last_notable_at":   Timestamp(date: Date()),
                    "last_notable_used": false,
                ])
                lastResult = "✅ Fake notable moment set: \"\(fakeText)\". Now run 'Simulate 26h inactivity' then 'Check + inject into chat' — the injected message should reference this specifically, confirming the Cloud Function callback path works."
            } catch {
                lastResult = "⚠️ Failed: \(error.localizedDescription)"
            }
            isSimulating = false
        }
    }

    // MARK: - Force memory consolidation (bypasses weekly interval)
    // Calls consolidateMemories directly, the same way
    // MemoryConsolidationService does — but skips the "has 7 days
    // passed" check entirely, since that check exists purely to keep
    // production cost proportional to real engagement, not to protect
    // anything during testing. Requires at least 10 messages in the
    // last 14 days for the Cloud Function to actually do anything —
    // have a real conversation first if this returns 0 created/resolved.
    private func forceConsolidateMemories() {
        guard !isSimulating else { return }
        isSimulating = true

        Task {
            do {
                let result = try await Functions.functions()
                    .httpsCallable("consolidateMemories")
                    .call([:])

                if let data = result.data as? [String: Any] {
                    let created  = data["created"]  as? Int ?? 0
                    let resolved = data["resolved"] as? Int ?? 0
                    lastResult = "✅ Consolidation ran: \(created) new memories created, \(resolved) resolved. Open the memories card (brain icon in chat) to check."
                } else {
                    lastResult = "✅ Consolidation ran, but couldn't parse the result shape."
                }
            } catch {
                lastResult = "⚠️ Failed: \(error.localizedDescription)"
            }
            isSimulating = false
        }
    }

    private func fillDemoStreakData() {
        guard let uid = authViewModel.userSession?.uid else { return }

        let calendar = Calendar.current
        let now = Date()
        let dayOfMonth = calendar.component(.day, from: now)

        var activeDays: [String] = []
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")

        for day in 1...dayOfMonth {
            if day == 4 { continue }
            var comps = calendar.dateComponents([.year, .month], from: now)
            comps.day = day
            if let date = calendar.date(from: comps) {
                activeDays.append(formatter.string(from: date))
            }
        }

        let monthKey: String = {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM"
            f.locale = Locale(identifier: "en_US_POSIX")
            return f.string(from: now)
        }()

        let updates: [String: Any] = [
            "active_days":     activeDays,
            "longest_streak":  21,
            "streak_count":    dayOfMonth >= 4 ? dayOfMonth - 4 : dayOfMonth,
            "monthly_stats.\(monthKey).notable_count": 3,
            "monthly_stats.\(monthKey).messages": 87,
        ]

        Firestore.firestore().collection("users").document(uid).updateData(updates) { error in
            if let error {
                lastResult = "⚠️ Failed: \(error.localizedDescription)"
            } else {
                lastResult = "✅ Written to Firestore. Fully close and reopen the app (not just the card) — authViewModel.currentUser is cached locally and only refreshes on relaunch."
            }
        }
    }

    private func checkNow() {
        guard
            let uid = authViewModel.userSession?.uid,
            !isSimulating
        else { return }

        isSimulating = true
        Task {
            if let message = await service.handleAppForegrounded(uid: uid) {
                lastResult = "✅ Would inject: \"\(message)\""
            } else {
                lastResult = "❌ No message returned (either no pending message, or elapsed time below threshold)"
            }
            isSimulating = false
        }
    }

    // MARK: - Test new-day greeting
    // Tests BOTH halves of the fix together: the fresh eligibility
    // check (shouldShowNewDayGreeting, based on dailyMessageDate) and
    // the actual generation call — since a passing eligibility check
    // with a failing/empty generation would still mean nothing shows
    // up in the real app, this needs to verify the whole path, not
    // just the boolean.
    private func testNewDayGreeting() {
        guard let uid = authViewModel.userSession?.uid, !isSimulating else { return }

        isSimulating = true
        Task {
            let eligible = await service.shouldShowNewDayGreeting(uid: uid)

            if !eligible {
                lastResult = "ℹ️ Not eligible right now — dailyMessageDate already shows today, meaning a message has already been sent today. This is correct behavior if you've talked to Onyx today already, not a bug."
                isSimulating = false
                return
            }

            if let greeting = await service.generateNewDayGreeting(uid: uid) {
                lastResult = "✅ Eligible, and generated: \"\(greeting)\". In the real app this would inject as the first message on next open, as long as no pending notification message takes priority instead."
            } else {
                lastResult = "⚠️ Eligible, but generation returned nil — check the generateNewDayGreeting Cloud Function logs."
            }
            isSimulating = false
        }
    }

    private func checkAndInject() {
        guard
            let uid = authViewModel.userSession?.uid,
            !isSimulating
        else { return }

        isSimulating = true
        Task {
            if let message = await service.handleAppForegrounded(uid: uid) {
                NotificationCenter.default.post(
                    name: .onyxDebugInjectRequested,
                    object: message
                )
                lastResult = "✅ Injected — go check HomeView/ChatView"
            } else {
                lastResult = "❌ Nothing to inject (check timing/threshold)"
            }
            isSimulating = false
        }
    }
}
#endif
*/
