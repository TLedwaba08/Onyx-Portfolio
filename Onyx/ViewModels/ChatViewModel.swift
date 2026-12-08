//
//  ChatViewModel.swift
//  Onyx
//
//  Created on 2026/06/16.
//

import Foundation
import Combine
import SuperwallKit
import StoreKit
import FirebaseFirestore

@MainActor
final class ChatViewModel: ObservableObject {

    @Published var messages: [ChatMessage] = []
    @Published var isLoading: Bool = false
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var isLoadingHistory = false

    @Published var lastVoiceReply: String?
    @Published var voiceState: VoiceState = .idle

    private let service             = APIService()
    private let conversationService = ConversationService()
    private let memoriesService     = MemoriesService()
    @Published var voiceOutput      = VoiceOutputManager()
    private var cancellables        = Set<AnyCancellable>()
    private var errorRevertWorkItem: DispatchWorkItem?

    // Injected from HomeView so Onyx knows who it's talking to.
    var userName: String = ""

    // Injected from HomeView, same pattern as userName — gives regular
    // conversation the same context (streak, active memories) that the
    // proactive-message system already has, so this feels like one
    // coherent system rather than context only existing for check-ins.
    var streakCount: Int = 0
    var activeMemories: [String] = []

    // Holds a transcript specifically from the voice-edit flow — set
    // when the user taps the edit button during recording, consumed by
    // ChatView on appear to pre-fill its input field. Distinct from the
    // normal record-and-send-directly flow, which never navigates and
    // doesn't use this at all.
    @Published var pendingVoiceTranscript: String? = nil

    // True only when the most recent send went through sendVoice(),
    // not the plain text send() — gates whether HomeInputRow should
    // automatically reopen the mic once Onyx finishes speaking. A text
    // message getting a reply shouldn't suddenly pop the mic open;
    // only a genuine ongoing voice exchange should keep flowing.
    @Published var lastSendWasVoice = false

    // Defaults to true (fail-closed) — only explicitly set false by
    // HomeView when the real Firestore value confirms this is a
    // genuinely first-time user. This way, if the flag somehow fails
    // to load, a returning user never incorrectly sees the new-user
    // suggested-questions empty state.
    @Published var hasSentFirstMessage: Bool = true

    private var uid: String?

    // MARK: - Paywall gating
    // Free users get 15 messages/day — enough for one genuine, satisfying
    // conversation, not enough to replace the reason to come back tomorrow.
    // Subscribers (checked via the "pro" entitlement) skip this entirely.
    private let dailyMessageCap = 15

    // MARK: - API history (rolling window — last 20 messages only)
    // Caps context sent to DeepSeek to control token costs while keeping
    // Onyx's memory of recent conversation intact.
    private var apiHistory: [APIMessage] {
        messages.suffix(20).map {
            APIMessage(role: $0.isUser ? "user" : "assistant", content: $0.text)
        }
    }

    init() {
        voiceOutput.$isSpeaking
            .receive(on: DispatchQueue.main)
            .assign(to: &$isSpeaking)
    }

    // MARK: - Session setup
    /// Call this from HomeView.onAppear (or ChatView.onAppear) once auth
    /// is confirmed. Loads message history from Firestore so Onyx
    /// remembers previous conversations across sessions.
    func setupSession(uid: String) {
        guard self.uid != uid else { return } // already loaded for this user
        self.uid = uid
        Task { await loadHistory() }
    }

    /// FIXES the memory-staleness bug — previously activeMemories was
    /// fetched exactly once, in HomeView.onAppear, and never refreshed
    /// for the rest of the app session. That meant resolved/updated
    /// memories from a consolidation run mid-session, or from a manual
    /// resolve/forget action in MemoriesCard, never actually reached
    /// the live conversation until the app was fully relaunched. Call
    /// this whenever the underlying memory data might have changed —
    /// on session setup, and again after any consolidation run.
    func refreshMemories() async {
        guard let uid else { return }
        activeMemories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }
    }

    // MARK: - Clear actions
    /// Three separate granular actions, all genuinely destructive and
    /// irreversible — confirmation happens in ChatView before any of
    /// these are ever called, these methods just execute once the user
    /// has already confirmed.
    func clearChatOnly() async {
        guard let uid else { return }
        await conversationService.deleteAllMessages(uid: uid)
        messages = []
    }

    func clearMemoryOnly() async {
        guard let uid else { return }
        await memoriesService.deleteAll(uid: uid)
        activeMemories = []
    }

    func clearConversationAndMemory() async {
        guard let uid else { return }
        await conversationService.deleteAllMessages(uid: uid)
        await memoriesService.deleteAll(uid: uid)
        messages = []
        activeMemories = []
    }

    /// Single-message deletion for the bubble long-press interaction.
    /// Removes locally first for an immediate, responsive feel, then
    /// deletes from Firestore in the background.
    func deleteMessage(_ message: ChatMessage) {
        guard let uid else { return }
        messages.removeAll { $0.id == message.id }
        Task { await conversationService.deleteMessage(messageId: message.id, uid: uid) }
    }

    // MARK: - Pinning
    // Capped deliberately small — pinning is for a handful of
    // genuinely meaningful messages, not a second history mechanism.
    // When the cap is hit, the new pin is rejected and a banner
    // message is set for ChatView to show, rather than silently
    // replacing the oldest pin — the whole point of pinning is "I
    // decided this matters," so quietly dropping an existing pin
    // without the user's say would undermine that.
    private let maxPinnedMessages = 5

    @Published var pinLimitBannerMessage: String? = nil

    var pinnedMessages: [ChatMessage] {
        messages.filter { $0.isPinned }
    }

    func togglePin(_ message: ChatMessage) {
        guard let uid, let index = messages.firstIndex(where: { $0.id == message.id }) else { return }

        if messages[index].isPinned {
            messages[index].isPinned = false
            Task { await conversationService.setPinned(false, messageId: message.id, uid: uid) }
        } else {
            guard pinnedMessages.count < maxPinnedMessages else {
                pinLimitBannerMessage = "already got \(maxPinnedMessages) pinned, unpin one first"
                return
            }
            messages[index].isPinned = true
            Task { await conversationService.setPinned(true, messageId: message.id, uid: uid) }
        }
    }

    // MARK: - First-message tracking
    /// Called after a successful send — a no-op if the flag is already
    /// true, so this only ever writes to Firestore once, on someone's
    /// genuine first-ever message.
    private func markFirstMessageSentIfNeeded() {
        guard !hasSentFirstMessage, let uid else { return }
        hasSentFirstMessage = true
        Task {
            try? await Firestore.firestore().collection("users").document(uid)
                .updateData(["has_sent_first_message": true])
        }
    }

    private func loadHistory() async {
        guard let uid else { return }
        isLoadingHistory = true
        do {
            let history = try await conversationService.loadHistory(uid: uid, limit: 60)
            // Only populate if messages is empty — don't overwrite any
            // messages that arrived while history was loading.
            if messages.isEmpty {
                messages = history
            }
        } catch {
            print("⚠️ loadHistory error")
        }
        isLoadingHistory = false
    }

    // MARK: - Timestamp
    private func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: Date())
    }

    // Strips em dashes / en dashes / dash-punctuation from Onyx's replies
    // before they ever reach the chat bubble or get saved to Firestore.
    // The system prompt asks the model not to use these, but LLMs have a
    // strong learned habit of reaching for them regardless — this backstop
    // catches every variant so none of them ever show up visually.
    private func cleanReply(_ text: String) -> String {
        var output = text

        // Em dash and en dash, with or without surrounding spaces
        output = output.replacingOccurrences(of: " — ", with: ", ")
        output = output.replacingOccurrences(of: "—", with: ", ")
        output = output.replacingOccurrences(of: " – ", with: ", ")
        output = output.replacingOccurrences(of: "–", with: ", ")

        // Double hyphen used as a dash substitute
        output = output.replacingOccurrences(of: " -- ", with: ", ")
        output = output.replacingOccurrences(of: "--", with: ", ")

        // Single hyphen used as a dash (surrounded by spaces, not a
        // hyphenated word like "well-known" which has no spaces around it)
        output = output.replacingOccurrences(
            of: #"\s+-\s+"#,
            with: ", ",
            options: .regularExpression
        )

        // Clean up any double commas or comma-space artifacts left behind
        output = output.replacingOccurrences(of: ",,", with: ",")
        output = output.replacingOccurrences(of: ", ,", with: ",")

        // Backstop for paragraph breaks — the system prompt asks the
        // model to keep replies as one continuous flow even when
        // combining a reaction with a follow-up, but LLMs don't follow
        // every instruction perfectly every time. Any run of multiple
        // newlines (a visual paragraph break) gets collapsed to a
        // single space, the same "ask nicely in the prompt, AND
        // guarantee it in code" pattern already used for dashes above.
        // This is specifically for what's SEEN in the chat bubble —
        // SpeechFormatter already handles this separately for voice.
        output = output.replacingOccurrences(
            of: #"\n\s*\n+"#,
            with: " ",
            options: .regularExpression
        )
        output = output.replacingOccurrences(of: "\n", with: " ")

        // Collapse any resulting double spaces from the above
        output = output.replacingOccurrences(
            of: #" {2,}"#,
            with: " ",
            options: .regularExpression
        )

        return output
    }

    /// Detects the hidden |||NOTABLE||| marker the model appends to
    /// emotionally significant replies, strips it out, and returns both
    /// the clean text and whether it was flagged. Never shown to the user.
    private func extractNotableFlag(_ text: String) -> (text: String, isNotable: Bool) {
        let marker = "|||NOTABLE|||"
        if text.contains(marker) {
            let stripped = text.replacingOccurrences(of: marker, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (stripped, true)
        }
        return (text, false)
    }

    func setListening(_ value: Bool) { isListening = value }

    // MARK: - Paywall gating
    /// Checks StoreKit 2 directly for whether the current active
    /// subscription is still in its introductory (free trial) period.
    /// Superwall's subscriptionStatus alone can't distinguish this — it
    /// shows .active for both a trialing user and a genuinely paying
    /// one, but we deliberately want the daily cap to still apply
    /// during the trial to avoid a heavy user running up real API
    /// costs for free before cancelling right before being charged.
    private func isCurrentlyInFreeTrial() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.offerType == .introductory {
                return true
            }
        }
        return false
    }

    /// Whether the user should get the premium Chirp 3: HD voice
    /// (genuinely paying subscribers) versus Neural2 (free and trial
    /// users alike, matching the free/trial tier plan). Reuses the
    /// exact same trial-detection logic as the message cap, so voice
    /// tier and message-cap enforcement never disagree about whether
    /// someone is "genuinely" subscribed.
    private func isGenuinelySubscribedForVoice() async -> Bool {
        guard case .active(let entitlements) = Superwall.shared.subscriptionStatus,
              entitlements.contains(where: { $0.id == "pro" })
        else { return false }

        return !(await isCurrentlyInFreeTrial())
    }

    /// Checks whether this message is allowed to send.
    ///
    /// - Genuinely paying subscribers (active entitlement, NOT currently
    ///   in the free trial period) skip both caps entirely.
    /// - Everyone else gets checked against TWO independent caps: one
    ///   tied to their account, one tied to their physical device
    ///   (via Keychain-persisted ID). Both must have room for the
    ///   message to send — this closes the gap where someone creates a
    ///   fresh throwaway account specifically to reset their allowance,
    ///   since the device-level count doesn't reset just because the
    ///   account did.
    ///
    /// If either cap is hit, presents the paywall via Superwall and
    /// returns false — caller should not proceed with sending.
    private func canSendMessage() async -> Bool {
        if case .active(let entitlements) = Superwall.shared.subscriptionStatus,
           entitlements.contains(where: { $0.id == "pro" }) {

            let inTrial = await isCurrentlyInFreeTrial()
            if !inTrial {
                // FIXED — genuinely paying subscribers skip cap
                // enforcement (correct, caps don't apply to them), but
                // this branch previously skipped ALL Firestore writes
                // too, meaning dailyMessageDate never updated for this
                // entire user segment. Every other system depending on
                // that field (new-day greeting, streak reminder) read
                // it as permanently stale for subscribers. Still no
                // caps here — just record the date, decoupled from
                // cap-checking entirely.
                if let uid {
                    await conversationService.recordDailyMessageDateOnly(uid: uid)
                }
                return true
            }
        }

        guard let uid else { return true } // no session yet — fail open

        let deviceID = DeviceIdentifierService.getOrCreateDeviceID()

        // Check both caps. Order doesn't matter much here, but checking
        // device first avoids an unnecessary account-level write if the
        // device is already at its limit.
        let deviceResult = await conversationService.checkAndIncrementDeviceMessageCount(
            deviceID: deviceID,
            dailyCap: dailyMessageCap
        )

        guard deviceResult.isAllowed else {
            Superwall.shared.register(placement: "message_limit_reached")
            return false
        }

        let accountResult = await conversationService.checkAndIncrementDailyMessageCount(
            uid: uid,
            dailyCap: dailyMessageCap
        )

        if !accountResult.isAllowed {
            Superwall.shared.register(placement: "message_limit_reached")
        }

        return accountResult.isAllowed
    }

    // MARK: - Proactive message injection
    /// Called when the user returns after a genuine period of inactivity
    /// and Onyx has something waiting — inserts it as if Onyx spoke first
    /// while they were away, and persists it to Firestore like any other
    /// Onyx message so it shows up correctly in history afterward.
    func injectProactiveMessage(_ text: String) {
        guard let uid else { return }
        let message = ChatMessage(text: text, time: timestamp(), isUser: false)
        messages.append(message)
        Task {
            try? await conversationService.save(message: message, uid: uid)
        }
    }

    // MARK: - Error helpers
    private func emitError(_ message: String) {
        NotificationCenter.default.post(name: .voiceError, object: message)
    }

    private func triggerErrorState() {
        errorRevertWorkItem?.cancel()
        voiceState = .errored

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.voiceState == .errored else { return }
            self.voiceState = .idle
        }
        errorRevertWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    // MARK: - Error copy
    private let apiFailureLines = [
        "That didn't go through. Try again.",
        "Something's off on my end. Say that again.",
        "Lost that one. One more time.",
        "Didn't land. Try again.",
        "That got nowhere. Try again."
    ]
    private let speechFailureLines = [
        "Can't talk right now. Read it instead.",
        "My voice gave out. Text will have to do.",
        "Not speaking today apparently. Check the chat.",
        "Audio's down. You're reading this one."
    ]
    private let emptyReplyLines = [
        "…I forgot what I was about to say.",
        "Give me a second. My brain lagged.",
        "That was almost a thought.",
        "I had it. It's gone now.",
        "Processing… never mind."
    ]

    // MARK: - Text mode send
    func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lastSendWasVoice = false

        Task {
            // Check the gate BEFORE appending anything — if blocked, the
            // paywall shows and nothing about this message ever appears
            // in the chat, rather than showing the user's text with no
            // reply and a paywall popping up over it (confusing).
            guard await canSendMessage() else { return }

            let userMessage = ChatMessage(text: trimmed, time: timestamp(), isUser: true)
            messages.append(userMessage)
            isLoading = true

            do {
                let reply = try await service.send(
                    messages: apiHistory,
                    userName: userName,
                    streakCount: streakCount,
                    activeMemories: activeMemories
                )
                let (cleanedText, isNotable) = extractNotableFlag(cleanReply(reply))
                let onyxMessage = ChatMessage(text: cleanedText, time: timestamp(), isUser: false, isNotable: isNotable)
                messages.append(onyxMessage)
                markFirstMessageSentIfNeeded()

                // Persist both to Firestore
                if let uid {
                    await conversationService.savePair(userMessage: userMessage, onyxReply: onyxMessage, uid: uid)
                    await conversationService.recordMessageSent(uid: uid)
                    if isNotable {
                        await conversationService.recordNotableMoment(cleanedText, uid: uid)
                    }
                    // FIXED — previously the streak reminder only got
                    // re-evaluated (and potentially cancelled) when the
                    // app next foregrounded. If someone messaged Onyx
                    // and simply kept using the app without a fresh
                    // background/foreground cycle before 8pm, an
                    // already-scheduled reminder from earlier that same
                    // day never got a chance to be cancelled, even
                    // though they'd genuinely already talked to him.
                    // Cancelling right here, the moment a message
                    // genuinely sends, closes that gap regardless of
                    // whether the app ever reopens again that day.
                    NotificationManager.shared.cancelStreakReminder()
                }
            } catch {
                let fallback     = apiFailureLines.randomElement()!
                let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                messages.append(errorMessage)
                triggerErrorState()
                if let uid { try? await conversationService.save(message: errorMessage, uid: uid) }
            }
            isLoading = false
        }
    }

    // MARK: - Voice mode send
    func sendVoice(transcript: String) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lastSendWasVoice = true

        Task {
            guard await canSendMessage() else { return }

            let userMessage = ChatMessage(text: trimmed, time: timestamp(), isUser: true)
            messages.append(userMessage)
            isLoading = true

            do {
                let reply      = try await service.send(
                    messages: apiHistory,
                    userName: userName,
                    streakCount: streakCount,
                    activeMemories: activeMemories
                )
                let (finalReply, isNotable) = extractNotableFlag(
                    cleanReply(reply.trimmingCharacters(in: .whitespacesAndNewlines))
                )

                // isLoading stays true through audio generation too — not
                // released right after the text reply arrives. Voice
                // generation is now a real network call (cloud TTS), so
                // releasing isLoading early left a gap where neither
                // isLoading nor isSpeaking was true, which fell back to
                // idle — the exact "flashes back to idle" bug between
                // thinking and speaking. Now it stays true until
                // speakOrFallback has actually started playback (at
                // which point isSpeaking picks up seamlessly instead).

                if finalReply.isEmpty {
                    let fallback     = emptyReplyLines.randomElement()!
                    let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                    lastVoiceReply   = fallback
                    // Empty reply is a quirk, not a failure — don't show the error glyph.
                    // Just speak the fallback line and move on.
                    emitError(fallback)

                    // FIXED — save now happens BEFORE playback, not
                    // after. Previously this waited for speakOrFallback
                    // (the full TTS network call plus entire audio
                    // playback duration) to complete before ever saving
                    // to Firestore — a window that could be many
                    // seconds long. If the app was backgrounded or
                    // interrupted anywhere in that window, the save
                    // simply never happened, even though the message
                    // had already fully appeared and been heard. Text
                    // messages never had this exposure, since they save
                    // immediately after generating the reply — voice
                    // now matches that same discipline.
                    if let uid { await conversationService.savePair(userMessage: userMessage, onyxReply: errorMessage, uid: uid) }

                    await speakOrFallback(fallback, addToHistory: true)
                    isLoading = false
                } else {
                    let onyxMessage = ChatMessage(text: finalReply, time: timestamp(), isUser: false, isNotable: isNotable)
                    messages.append(onyxMessage)
                    markFirstMessageSentIfNeeded()
                    lastVoiceReply  = finalReply

                    // FIXED — same reasoning as above: save immediately,
                    // before the lengthy playback window, not after.
                    if let uid {
                        await conversationService.savePair(userMessage: userMessage, onyxReply: onyxMessage, uid: uid)
                        await conversationService.recordMessageSent(uid: uid)
                        if isNotable {
                            await conversationService.recordNotableMoment(finalReply, uid: uid)
                        }
                        // FIXED — same reasoning as the text-send path:
                        // cancel the reminder the moment a message
                        // genuinely sends, not just on the next app open.
                        NotificationManager.shared.cancelStreakReminder()
                    }

                    await speakOrFallback(finalReply, addToHistory: false)
                    isLoading = false
                }

            } catch {
                isLoading = false
                let fallback     = apiFailureLines.randomElement()!
                let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                lastVoiceReply   = fallback
                triggerErrorState()
                emitError(fallback)
                // FIXED — same reasoning as above: save before playback.
                if let uid { await conversationService.savePair(userMessage: userMessage, onyxReply: errorMessage, uid: uid) }
                await speakOrFallback(fallback, addToHistory: true)
            }
        }
    }

    // MARK: - Debug speech trigger (DEBUG builds only)
    // Bypasses the entire recording pipeline entirely — for capturing
    // App Store screenshots of Onyx actually talking without needing
    // Simulator's mic to cooperate at all, since the speaking/mouth
    // animation only depends on voice OUTPUT, not input.
    #if DEBUG
    func debugTriggerSpeech(_ text: String) {
        Task { await speakOrFallback(text, addToHistory: true) }
    }
    #endif

    // MARK: - Speech output
    private func speakOrFallback(_ text: String, addToHistory: Bool) async {
        if addToHistory {
            messages.append(ChatMessage(text: text, time: timestamp(), isUser: false))
        }

        let formatted = SpeechFormatter.format(text)
        let isSubscribed = await isGenuinelySubscribedForVoice()

        do {
            try await voiceOutput.speak(formatted, isSubscribed: isSubscribed)
        } catch {
            // Cloud TTS call failed (network issue, Cloud Function error,
            // etc.) — same fallback UX as before, just reached via a
            // caught error now instead of a synchronous canSpeak check,
            // since voice generation is a real network call now.
            let fallback = speechFailureLines.randomElement()!
            triggerErrorState()
            emitError(fallback)
        }
    }
}

/*
import Foundation
import Combine
import SuperwallKit
import StoreKit
import FirebaseFirestore

@MainActor
final class ChatViewModel: ObservableObject {

    @Published var messages: [ChatMessage] = []
    @Published var isLoading: Bool = false
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var isLoadingHistory = false

    @Published var lastVoiceReply: String?
    @Published var voiceState: VoiceState = .idle

    private let service             = APIService()
    private let conversationService = ConversationService()
    private let memoriesService     = MemoriesService()
    @Published var voiceOutput      = VoiceOutputManager()
    private var cancellables        = Set<AnyCancellable>()
    private var errorRevertWorkItem: DispatchWorkItem?

    // Injected from HomeView so Onyx knows who it's talking to.
    var userName: String = ""

    // Injected from HomeView, same pattern as userName — gives regular
    // conversation the same context (streak, active memories) that the
    // proactive-message system already has, so this feels like one
    // coherent system rather than context only existing for check-ins.
    var streakCount: Int = 0
    var activeMemories: [String] = []

    // Holds a transcript specifically from the voice-edit flow — set
    // when the user taps the edit button during recording, consumed by
    // ChatView on appear to pre-fill its input field. Distinct from the
    // normal record-and-send-directly flow, which never navigates and
    // doesn't use this at all.
    @Published var pendingVoiceTranscript: String? = nil

    // True only when the most recent send went through sendVoice(),
    // not the plain text send() — gates whether HomeInputRow should
    // automatically reopen the mic once Onyx finishes speaking. A text
    // message getting a reply shouldn't suddenly pop the mic open;
    // only a genuine ongoing voice exchange should keep flowing.
    @Published var lastSendWasVoice = false

    // Defaults to true (fail-closed) — only explicitly set false by
    // HomeView when the real Firestore value confirms this is a
    // genuinely first-time user. This way, if the flag somehow fails
    // to load, a returning user never incorrectly sees the new-user
    // suggested-questions empty state.
    @Published var hasSentFirstMessage: Bool = true

    private var uid: String?

    // MARK: - Paywall gating
    // Free users get 15 messages/day — enough for one genuine, satisfying
    // conversation, not enough to replace the reason to come back tomorrow.
    // Subscribers (checked via the "pro" entitlement) skip this entirely.
    private let dailyMessageCap = 15

    // MARK: - API history (rolling window — last 20 messages only)
    // Caps context sent to DeepSeek to control token costs while keeping
    // Onyx's memory of recent conversation intact.
    private var apiHistory: [APIMessage] {
        messages.suffix(20).map {
            APIMessage(role: $0.isUser ? "user" : "assistant", content: $0.text)
        }
    }

    init() {
        voiceOutput.$isSpeaking
            .receive(on: DispatchQueue.main)
            .assign(to: &$isSpeaking)
    }

    // MARK: - Session setup
    /// Call this from HomeView.onAppear (or ChatView.onAppear) once auth
    /// is confirmed. Loads message history from Firestore so Onyx
    /// remembers previous conversations across sessions.
    func setupSession(uid: String) {
        guard self.uid != uid else { return } // already loaded for this user
        self.uid = uid
        Task { await loadHistory() }
    }

    /// FIXES the memory-staleness bug — previously activeMemories was
    /// fetched exactly once, in HomeView.onAppear, and never refreshed
    /// for the rest of the app session. That meant resolved/updated
    /// memories from a consolidation run mid-session, or from a manual
    /// resolve/forget action in MemoriesCard, never actually reached
    /// the live conversation until the app was fully relaunched. Call
    /// this whenever the underlying memory data might have changed —
    /// on session setup, and again after any consolidation run.
    func refreshMemories() async {
        guard let uid else { return }
        activeMemories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }
    }

    // MARK: - Clear actions
    /// Three separate granular actions, all genuinely destructive and
    /// irreversible — confirmation happens in ChatView before any of
    /// these are ever called, these methods just execute once the user
    /// has already confirmed.
    func clearChatOnly() async {
        guard let uid else { return }
        await conversationService.deleteAllMessages(uid: uid)
        messages = []
    }

    func clearMemoryOnly() async {
        guard let uid else { return }
        await memoriesService.deleteAll(uid: uid)
        activeMemories = []
    }

    func clearConversationAndMemory() async {
        guard let uid else { return }
        await conversationService.deleteAllMessages(uid: uid)
        await memoriesService.deleteAll(uid: uid)
        messages = []
        activeMemories = []
    }

    /// Single-message deletion for the bubble long-press interaction.
    /// Removes locally first for an immediate, responsive feel, then
    /// deletes from Firestore in the background.
    func deleteMessage(_ message: ChatMessage) {
        guard let uid else { return }
        messages.removeAll { $0.id == message.id }
        Task { await conversationService.deleteMessage(messageId: message.id, uid: uid) }
    }

    // MARK: - Pinning
    // Capped deliberately small — pinning is for a handful of
    // genuinely meaningful messages, not a second history mechanism.
    // When the cap is hit, the new pin is rejected and a banner
    // message is set for ChatView to show, rather than silently
    // replacing the oldest pin — the whole point of pinning is "I
    // decided this matters," so quietly dropping an existing pin
    // without the user's say would undermine that.
    private let maxPinnedMessages = 5

    @Published var pinLimitBannerMessage: String? = nil

    var pinnedMessages: [ChatMessage] {
        messages.filter { $0.isPinned }
    }

    func togglePin(_ message: ChatMessage) {
        guard let uid, let index = messages.firstIndex(where: { $0.id == message.id }) else { return }

        if messages[index].isPinned {
            messages[index].isPinned = false
            Task { await conversationService.setPinned(false, messageId: message.id, uid: uid) }
        } else {
            guard pinnedMessages.count < maxPinnedMessages else {
                pinLimitBannerMessage = "already got \(maxPinnedMessages) pinned, unpin one first"
                return
            }
            messages[index].isPinned = true
            Task { await conversationService.setPinned(true, messageId: message.id, uid: uid) }
        }
    }

    // MARK: - First-message tracking
    /// Called after a successful send — a no-op if the flag is already
    /// true, so this only ever writes to Firestore once, on someone's
    /// genuine first-ever message.
    private func markFirstMessageSentIfNeeded() {
        guard !hasSentFirstMessage, let uid else { return }
        hasSentFirstMessage = true
        Task {
            try? await Firestore.firestore().collection("users").document(uid)
                .updateData(["has_sent_first_message": true])
        }
    }

    private func loadHistory() async {
        guard let uid else { return }
        isLoadingHistory = true
        do {
            let history = try await conversationService.loadHistory(uid: uid, limit: 60)
            // Only populate if messages is empty — don't overwrite any
            // messages that arrived while history was loading.
            if messages.isEmpty {
                messages = history
            }
        } catch {
            print("⚠️ loadHistory error")
        }
        isLoadingHistory = false
    }

    // MARK: - Timestamp
    private func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: Date())
    }

    // Strips em dashes / en dashes / dash-punctuation from Onyx's replies
    // before they ever reach the chat bubble or get saved to Firestore.
    // The system prompt asks the model not to use these, but LLMs have a
    // strong learned habit of reaching for them regardless — this backstop
    // catches every variant so none of them ever show up visually.
    private func cleanReply(_ text: String) -> String {
        var output = text

        // Em dash and en dash, with or without surrounding spaces
        output = output.replacingOccurrences(of: " — ", with: ", ")
        output = output.replacingOccurrences(of: "—", with: ", ")
        output = output.replacingOccurrences(of: " – ", with: ", ")
        output = output.replacingOccurrences(of: "–", with: ", ")

        // Double hyphen used as a dash substitute
        output = output.replacingOccurrences(of: " -- ", with: ", ")
        output = output.replacingOccurrences(of: "--", with: ", ")

        // Single hyphen used as a dash (surrounded by spaces, not a
        // hyphenated word like "well-known" which has no spaces around it)
        output = output.replacingOccurrences(
            of: #"\s+-\s+"#,
            with: ", ",
            options: .regularExpression
        )

        // Clean up any double commas or comma-space artifacts left behind
        output = output.replacingOccurrences(of: ",,", with: ",")
        output = output.replacingOccurrences(of: ", ,", with: ",")

        // Backstop for paragraph breaks — the system prompt asks the
        // model to keep replies as one continuous flow even when
        // combining a reaction with a follow-up, but LLMs don't follow
        // every instruction perfectly every time. Any run of multiple
        // newlines (a visual paragraph break) gets collapsed to a
        // single space, the same "ask nicely in the prompt, AND
        // guarantee it in code" pattern already used for dashes above.
        // This is specifically for what's SEEN in the chat bubble —
        // SpeechFormatter already handles this separately for voice.
        output = output.replacingOccurrences(
            of: #"\n\s*\n+"#,
            with: " ",
            options: .regularExpression
        )
        output = output.replacingOccurrences(of: "\n", with: " ")

        // Collapse any resulting double spaces from the above
        output = output.replacingOccurrences(
            of: #" {2,}"#,
            with: " ",
            options: .regularExpression
        )

        return output
    }

    /// Detects the hidden |||NOTABLE||| marker the model appends to
    /// emotionally significant replies, strips it out, and returns both
    /// the clean text and whether it was flagged. Never shown to the user.
    private func extractNotableFlag(_ text: String) -> (text: String, isNotable: Bool) {
        let marker = "|||NOTABLE|||"
        if text.contains(marker) {
            let stripped = text.replacingOccurrences(of: marker, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (stripped, true)
        }
        return (text, false)
    }

    func setListening(_ value: Bool) { isListening = value }

    // MARK: - Paywall gating
    /// Checks StoreKit 2 directly for whether the current active
    /// subscription is still in its introductory (free trial) period.
    /// Superwall's subscriptionStatus alone can't distinguish this — it
    /// shows .active for both a trialing user and a genuinely paying
    /// one, but we deliberately want the daily cap to still apply
    /// during the trial to avoid a heavy user running up real API
    /// costs for free before cancelling right before being charged.
    private func isCurrentlyInFreeTrial() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.offerType == .introductory {
                return true
            }
        }
        return false
    }

    /// Whether the user should get the premium Chirp 3: HD voice
    /// (genuinely paying subscribers) versus Neural2 (free and trial
    /// users alike, matching the free/trial tier plan). Reuses the
    /// exact same trial-detection logic as the message cap, so voice
    /// tier and message-cap enforcement never disagree about whether
    /// someone is "genuinely" subscribed.
    private func isGenuinelySubscribedForVoice() async -> Bool {
        guard case .active(let entitlements) = Superwall.shared.subscriptionStatus,
              entitlements.contains(where: { $0.id == "pro" })
        else { return false }

        return !(await isCurrentlyInFreeTrial())
    }

    /// Checks whether this message is allowed to send.
    ///
    /// - Genuinely paying subscribers (active entitlement, NOT currently
    ///   in the free trial period) skip both caps entirely.
    /// - Everyone else gets checked against TWO independent caps: one
    ///   tied to their account, one tied to their physical device
    ///   (via Keychain-persisted ID). Both must have room for the
    ///   message to send — this closes the gap where someone creates a
    ///   fresh throwaway account specifically to reset their allowance,
    ///   since the device-level count doesn't reset just because the
    ///   account did.
    ///
    /// If either cap is hit, presents the paywall via Superwall and
    /// returns false — caller should not proceed with sending.
    private func canSendMessage() async -> Bool {
        if case .active(let entitlements) = Superwall.shared.subscriptionStatus,
           entitlements.contains(where: { $0.id == "pro" }) {

            let inTrial = await isCurrentlyInFreeTrial()
            if !inTrial {
                // FIXED — genuinely paying subscribers skip cap
                // enforcement (correct, caps don't apply to them), but
                // this branch previously skipped ALL Firestore writes
                // too, meaning dailyMessageDate never updated for this
                // entire user segment. Every other system depending on
                // that field (new-day greeting, streak reminder) read
                // it as permanently stale for subscribers. Still no
                // caps here — just record the date, decoupled from
                // cap-checking entirely.
                if let uid {
                    await conversationService.recordDailyMessageDateOnly(uid: uid)
                }
                return true
            }
        }

        guard let uid else { return true } // no session yet — fail open

        let deviceID = DeviceIdentifierService.getOrCreateDeviceID()

        // Check both caps. Order doesn't matter much here, but checking
        // device first avoids an unnecessary account-level write if the
        // device is already at its limit.
        let deviceResult = await conversationService.checkAndIncrementDeviceMessageCount(
            deviceID: deviceID,
            dailyCap: dailyMessageCap
        )

        guard deviceResult.isAllowed else {
            Superwall.shared.register(placement: "message_limit_reached")
            return false
        }

        let accountResult = await conversationService.checkAndIncrementDailyMessageCount(
            uid: uid,
            dailyCap: dailyMessageCap
        )

        if !accountResult.isAllowed {
            Superwall.shared.register(placement: "message_limit_reached")
        }

        return accountResult.isAllowed
    }

    // MARK: - Proactive message injection
    /// Called when the user returns after a genuine period of inactivity
    /// and Onyx has something waiting — inserts it as if Onyx spoke first
    /// while they were away, and persists it to Firestore like any other
    /// Onyx message so it shows up correctly in history afterward.
    func injectProactiveMessage(_ text: String) {
        guard let uid else { return }
        let message = ChatMessage(text: text, time: timestamp(), isUser: false)
        messages.append(message)
        Task {
            try? await conversationService.save(message: message, uid: uid)
        }
    }

    // MARK: - Error helpers
    private func emitError(_ message: String) {
        NotificationCenter.default.post(name: .voiceError, object: message)
    }

    private func triggerErrorState() {
        errorRevertWorkItem?.cancel()
        voiceState = .errored

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.voiceState == .errored else { return }
            self.voiceState = .idle
        }
        errorRevertWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    // MARK: - Error copy
    private let apiFailureLines = [
        "That didn't go through. Try again.",
        "Something's off on my end. Say that again.",
        "Lost that one. One more time.",
        "Didn't land. Try again.",
        "That got nowhere. Try again."
    ]
    private let speechFailureLines = [
        "Can't talk right now. Read it instead.",
        "My voice gave out. Text will have to do.",
        "Not speaking today apparently. Check the chat.",
        "Audio's down. You're reading this one."
    ]
    private let emptyReplyLines = [
        "…I forgot what I was about to say.",
        "Give me a second. My brain lagged.",
        "That was almost a thought.",
        "I had it. It's gone now.",
        "Processing… never mind."
    ]

    // MARK: - Text mode send
    func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lastSendWasVoice = false

        Task {
            // Check the gate BEFORE appending anything — if blocked, the
            // paywall shows and nothing about this message ever appears
            // in the chat, rather than showing the user's text with no
            // reply and a paywall popping up over it (confusing).
            guard await canSendMessage() else { return }

            let userMessage = ChatMessage(text: trimmed, time: timestamp(), isUser: true)
            messages.append(userMessage)
            isLoading = true

            do {
                let reply = try await service.send(
                    messages: apiHistory,
                    userName: userName,
                    streakCount: streakCount,
                    activeMemories: activeMemories
                )
                let (cleanedText, isNotable) = extractNotableFlag(cleanReply(reply))
                let onyxMessage = ChatMessage(text: cleanedText, time: timestamp(), isUser: false, isNotable: isNotable)
                messages.append(onyxMessage)
                markFirstMessageSentIfNeeded()

                // Persist both to Firestore
                if let uid {
                    await conversationService.savePair(userMessage: userMessage, onyxReply: onyxMessage, uid: uid)
                    await conversationService.recordMessageSent(uid: uid)
                    if isNotable {
                        await conversationService.recordNotableMoment(cleanedText, uid: uid)
                    }
                }
            } catch {
                let fallback     = apiFailureLines.randomElement()!
                let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                messages.append(errorMessage)
                triggerErrorState()
                if let uid { try? await conversationService.save(message: errorMessage, uid: uid) }
            }
            isLoading = false
        }
    }

    // MARK: - Voice mode send
    func sendVoice(transcript: String) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lastSendWasVoice = true

        Task {
            guard await canSendMessage() else { return }

            let userMessage = ChatMessage(text: trimmed, time: timestamp(), isUser: true)
            messages.append(userMessage)
            isLoading = true

            do {
                let reply      = try await service.send(
                    messages: apiHistory,
                    userName: userName,
                    streakCount: streakCount,
                    activeMemories: activeMemories
                )
                let (finalReply, isNotable) = extractNotableFlag(
                    cleanReply(reply.trimmingCharacters(in: .whitespacesAndNewlines))
                )

                // isLoading stays true through audio generation too — not
                // released right after the text reply arrives. Voice
                // generation is now a real network call (cloud TTS), so
                // releasing isLoading early left a gap where neither
                // isLoading nor isSpeaking was true, which fell back to
                // idle — the exact "flashes back to idle" bug between
                // thinking and speaking. Now it stays true until
                // speakOrFallback has actually started playback (at
                // which point isSpeaking picks up seamlessly instead).

                if finalReply.isEmpty {
                    let fallback     = emptyReplyLines.randomElement()!
                    let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                    lastVoiceReply   = fallback
                    // Empty reply is a quirk, not a failure — don't show the error glyph.
                    // Just speak the fallback line and move on.
                    emitError(fallback)

                    // FIXED — save now happens BEFORE playback, not
                    // after. Previously this waited for speakOrFallback
                    // (the full TTS network call plus entire audio
                    // playback duration) to complete before ever saving
                    // to Firestore — a window that could be many
                    // seconds long. If the app was backgrounded or
                    // interrupted anywhere in that window, the save
                    // simply never happened, even though the message
                    // had already fully appeared and been heard. Text
                    // messages never had this exposure, since they save
                    // immediately after generating the reply — voice
                    // now matches that same discipline.
                    if let uid { await conversationService.savePair(userMessage: userMessage, onyxReply: errorMessage, uid: uid) }

                    await speakOrFallback(fallback, addToHistory: true)
                    isLoading = false
                } else {
                    let onyxMessage = ChatMessage(text: finalReply, time: timestamp(), isUser: false, isNotable: isNotable)
                    messages.append(onyxMessage)
                    markFirstMessageSentIfNeeded()
                    lastVoiceReply  = finalReply

                    // FIXED — same reasoning as above: save immediately,
                    // before the lengthy playback window, not after.
                    if let uid {
                        await conversationService.savePair(userMessage: userMessage, onyxReply: onyxMessage, uid: uid)
                        await conversationService.recordMessageSent(uid: uid)
                        if isNotable {
                            await conversationService.recordNotableMoment(finalReply, uid: uid)
                        }
                    }

                    await speakOrFallback(finalReply, addToHistory: false)
                    isLoading = false
                }

            } catch {
                isLoading = false
                let fallback     = apiFailureLines.randomElement()!
                let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                lastVoiceReply   = fallback
                triggerErrorState()
                emitError(fallback)
                // FIXED — same reasoning as above: save before playback.
                if let uid { await conversationService.savePair(userMessage: userMessage, onyxReply: errorMessage, uid: uid) }
                await speakOrFallback(fallback, addToHistory: true)
            }
        }
    }

    // MARK: - Debug speech trigger (DEBUG builds only)
    // Bypasses the entire recording pipeline entirely — for capturing
    // App Store screenshots of Onyx actually talking without needing
    // Simulator's mic to cooperate at all, since the speaking/mouth
    // animation only depends on voice OUTPUT, not input.
    #if DEBUG
    func debugTriggerSpeech(_ text: String) {
        Task { await speakOrFallback(text, addToHistory: true) }
    }
    #endif

    // MARK: - Speech output
    private func speakOrFallback(_ text: String, addToHistory: Bool) async {
        if addToHistory {
            messages.append(ChatMessage(text: text, time: timestamp(), isUser: false))
        }

        let formatted = SpeechFormatter.format(text)
        let isSubscribed = await isGenuinelySubscribedForVoice()

        do {
            try await voiceOutput.speak(formatted, isSubscribed: isSubscribed)
        } catch {
            // Cloud TTS call failed (network issue, Cloud Function error,
            // etc.) — same fallback UX as before, just reached via a
            // caught error now instead of a synchronous canSpeak check,
            // since voice generation is a real network call now.
            let fallback = speechFailureLines.randomElement()!
            triggerErrorState()
            emitError(fallback)
        }
    }
}
*/

/*
import Foundation
import Combine
import SuperwallKit
import StoreKit
import FirebaseFirestore

@MainActor
final class ChatViewModel: ObservableObject {

    @Published var messages: [ChatMessage] = []
    @Published var isLoading: Bool = false
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var isLoadingHistory = false

    @Published var lastVoiceReply: String?
    @Published var voiceState: VoiceState = .idle

    private let service             = APIService()
    private let conversationService = ConversationService()
    private let memoriesService     = MemoriesService()
    @Published var voiceOutput      = VoiceOutputManager()
    private var cancellables        = Set<AnyCancellable>()
    private var errorRevertWorkItem: DispatchWorkItem?

    // Injected from HomeView so Onyx knows who it's talking to.
    var userName: String = ""

    // Injected from HomeView, same pattern as userName — gives regular
    // conversation the same context (streak, active memories) that the
    // proactive-message system already has, so this feels like one
    // coherent system rather than context only existing for check-ins.
    var streakCount: Int = 0
    var activeMemories: [String] = []

    // Holds a transcript specifically from the voice-edit flow — set
    // when the user taps the edit button during recording, consumed by
    // ChatView on appear to pre-fill its input field. Distinct from the
    // normal record-and-send-directly flow, which never navigates and
    // doesn't use this at all.
    @Published var pendingVoiceTranscript: String? = nil

    // True only when the most recent send went through sendVoice(),
    // not the plain text send() — gates whether HomeInputRow should
    // automatically reopen the mic once Onyx finishes speaking. A text
    // message getting a reply shouldn't suddenly pop the mic open;
    // only a genuine ongoing voice exchange should keep flowing.
    @Published var lastSendWasVoice = false

    // Defaults to true (fail-closed) — only explicitly set false by
    // HomeView when the real Firestore value confirms this is a
    // genuinely first-time user. This way, if the flag somehow fails
    // to load, a returning user never incorrectly sees the new-user
    // suggested-questions empty state.
    @Published var hasSentFirstMessage: Bool = true

    private var uid: String?

    // MARK: - Paywall gating
    // Free users get 15 messages/day — enough for one genuine, satisfying
    // conversation, not enough to replace the reason to come back tomorrow.
    // Subscribers (checked via the "pro" entitlement) skip this entirely.
    private let dailyMessageCap = 15

    // MARK: - API history (rolling window — last 20 messages only)
    // Caps context sent to DeepSeek to control token costs while keeping
    // Onyx's memory of recent conversation intact.
    private var apiHistory: [APIMessage] {
        messages.suffix(20).map {
            APIMessage(role: $0.isUser ? "user" : "assistant", content: $0.text)
        }
    }

    init() {
        voiceOutput.$isSpeaking
            .receive(on: DispatchQueue.main)
            .assign(to: &$isSpeaking)
    }

    // MARK: - Session setup
    /// Call this from HomeView.onAppear (or ChatView.onAppear) once auth
    /// is confirmed. Loads message history from Firestore so Onyx
    /// remembers previous conversations across sessions.
    func setupSession(uid: String) {
        guard self.uid != uid else { return } // already loaded for this user
        self.uid = uid
        Task { await loadHistory() }
    }

    /// FIXES the memory-staleness bug — previously activeMemories was
    /// fetched exactly once, in HomeView.onAppear, and never refreshed
    /// for the rest of the app session. That meant resolved/updated
    /// memories from a consolidation run mid-session, or from a manual
    /// resolve/forget action in MemoriesCard, never actually reached
    /// the live conversation until the app was fully relaunched. Call
    /// this whenever the underlying memory data might have changed —
    /// on session setup, and again after any consolidation run.
    func refreshMemories() async {
        guard let uid else { return }
        activeMemories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }
    }

    // MARK: - Clear actions
    /// Three separate granular actions, all genuinely destructive and
    /// irreversible — confirmation happens in ChatView before any of
    /// these are ever called, these methods just execute once the user
    /// has already confirmed.
    func clearChatOnly() async {
        guard let uid else { return }
        await conversationService.deleteAllMessages(uid: uid)
        messages = []
    }

    func clearMemoryOnly() async {
        guard let uid else { return }
        await memoriesService.deleteAll(uid: uid)
        activeMemories = []
    }

    func clearConversationAndMemory() async {
        guard let uid else { return }
        await conversationService.deleteAllMessages(uid: uid)
        await memoriesService.deleteAll(uid: uid)
        messages = []
        activeMemories = []
    }

    /// Single-message deletion for the bubble long-press interaction.
    /// Removes locally first for an immediate, responsive feel, then
    /// deletes from Firestore in the background.
    func deleteMessage(_ message: ChatMessage) {
        guard let uid else { return }
        messages.removeAll { $0.id == message.id }
        Task { await conversationService.deleteMessage(messageId: message.id, uid: uid) }
    }

    // MARK: - Pinning
    // Capped deliberately small — pinning is for a handful of
    // genuinely meaningful messages, not a second history mechanism.
    // When the cap is hit, the new pin is rejected and a banner
    // message is set for ChatView to show, rather than silently
    // replacing the oldest pin — the whole point of pinning is "I
    // decided this matters," so quietly dropping an existing pin
    // without the user's say would undermine that.
    private let maxPinnedMessages = 5

    @Published var pinLimitBannerMessage: String? = nil

    var pinnedMessages: [ChatMessage] {
        messages.filter { $0.isPinned }
    }

    func togglePin(_ message: ChatMessage) {
        guard let uid, let index = messages.firstIndex(where: { $0.id == message.id }) else { return }

        if messages[index].isPinned {
            messages[index].isPinned = false
            Task { await conversationService.setPinned(false, messageId: message.id, uid: uid) }
        } else {
            guard pinnedMessages.count < maxPinnedMessages else {
                pinLimitBannerMessage = "already got \(maxPinnedMessages) pinned, unpin one first"
                return
            }
            messages[index].isPinned = true
            Task { await conversationService.setPinned(true, messageId: message.id, uid: uid) }
        }
    }

    // MARK: - First-message tracking
    /// Called after a successful send — a no-op if the flag is already
    /// true, so this only ever writes to Firestore once, on someone's
    /// genuine first-ever message.
    private func markFirstMessageSentIfNeeded() {
        guard !hasSentFirstMessage, let uid else { return }
        hasSentFirstMessage = true
        Task {
            try? await Firestore.firestore().collection("users").document(uid)
                .updateData(["has_sent_first_message": true])
        }
    }

    private func loadHistory() async {
        guard let uid else { return }
        isLoadingHistory = true
        do {
            let history = try await conversationService.loadHistory(uid: uid, limit: 60)
            // Only populate if messages is empty — don't overwrite any
            // messages that arrived while history was loading.
            if messages.isEmpty {
                messages = history
            }
        } catch {
            print("⚠️ loadHistory error")
        }
        isLoadingHistory = false
    }

    // MARK: - Timestamp
    private func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: Date())
    }

    // Strips em dashes / en dashes / dash-punctuation from Onyx's replies
    // before they ever reach the chat bubble or get saved to Firestore.
    // The system prompt asks the model not to use these, but LLMs have a
    // strong learned habit of reaching for them regardless — this backstop
    // catches every variant so none of them ever show up visually.
    private func cleanReply(_ text: String) -> String {
        var output = text

        // Em dash and en dash, with or without surrounding spaces
        output = output.replacingOccurrences(of: " — ", with: ", ")
        output = output.replacingOccurrences(of: "—", with: ", ")
        output = output.replacingOccurrences(of: " – ", with: ", ")
        output = output.replacingOccurrences(of: "–", with: ", ")

        // Double hyphen used as a dash substitute
        output = output.replacingOccurrences(of: " -- ", with: ", ")
        output = output.replacingOccurrences(of: "--", with: ", ")

        // Single hyphen used as a dash (surrounded by spaces, not a
        // hyphenated word like "well-known" which has no spaces around it)
        output = output.replacingOccurrences(
            of: #"\s+-\s+"#,
            with: ", ",
            options: .regularExpression
        )

        // Clean up any double commas or comma-space artifacts left behind
        output = output.replacingOccurrences(of: ",,", with: ",")
        output = output.replacingOccurrences(of: ", ,", with: ",")

        // Backstop for paragraph breaks — the system prompt asks the
        // model to keep replies as one continuous flow even when
        // combining a reaction with a follow-up, but LLMs don't follow
        // every instruction perfectly every time. Any run of multiple
        // newlines (a visual paragraph break) gets collapsed to a
        // single space, the same "ask nicely in the prompt, AND
        // guarantee it in code" pattern already used for dashes above.
        // This is specifically for what's SEEN in the chat bubble —
        // SpeechFormatter already handles this separately for voice.
        output = output.replacingOccurrences(
            of: #"\n\s*\n+"#,
            with: " ",
            options: .regularExpression
        )
        output = output.replacingOccurrences(of: "\n", with: " ")

        // Collapse any resulting double spaces from the above
        output = output.replacingOccurrences(
            of: #" {2,}"#,
            with: " ",
            options: .regularExpression
        )

        return output
    }

    /// Detects the hidden |||NOTABLE||| marker the model appends to
    /// emotionally significant replies, strips it out, and returns both
    /// the clean text and whether it was flagged. Never shown to the user.
    private func extractNotableFlag(_ text: String) -> (text: String, isNotable: Bool) {
        let marker = "|||NOTABLE|||"
        if text.contains(marker) {
            let stripped = text.replacingOccurrences(of: marker, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (stripped, true)
        }
        return (text, false)
    }

    func setListening(_ value: Bool) { isListening = value }

    // MARK: - Paywall gating
    /// Checks StoreKit 2 directly for whether the current active
    /// subscription is still in its introductory (free trial) period.
    /// Superwall's subscriptionStatus alone can't distinguish this — it
    /// shows .active for both a trialing user and a genuinely paying
    /// one, but we deliberately want the daily cap to still apply
    /// during the trial to avoid a heavy user running up real API
    /// costs for free before cancelling right before being charged.
    private func isCurrentlyInFreeTrial() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.offerType == .introductory {
                return true
            }
        }
        return false
    }

    /// Whether the user should get the premium Chirp 3: HD voice
    /// (genuinely paying subscribers) versus Neural2 (free and trial
    /// users alike, matching the free/trial tier plan). Reuses the
    /// exact same trial-detection logic as the message cap, so voice
    /// tier and message-cap enforcement never disagree about whether
    /// someone is "genuinely" subscribed.
    private func isGenuinelySubscribedForVoice() async -> Bool {
        guard case .active(let entitlements) = Superwall.shared.subscriptionStatus,
              entitlements.contains(where: { $0.id == "pro" })
        else { return false }

        return !(await isCurrentlyInFreeTrial())
    }

    /// Checks whether this message is allowed to send.
    ///
    /// - Genuinely paying subscribers (active entitlement, NOT currently
    ///   in the free trial period) skip both caps entirely.
    /// - Everyone else gets checked against TWO independent caps: one
    ///   tied to their account, one tied to their physical device
    ///   (via Keychain-persisted ID). Both must have room for the
    ///   message to send — this closes the gap where someone creates a
    ///   fresh throwaway account specifically to reset their allowance,
    ///   since the device-level count doesn't reset just because the
    ///   account did.
    ///
    /// If either cap is hit, presents the paywall via Superwall and
    /// returns false — caller should not proceed with sending.
    private func canSendMessage() async -> Bool {
        if case .active(let entitlements) = Superwall.shared.subscriptionStatus,
           entitlements.contains(where: { $0.id == "pro" }) {

            let inTrial = await isCurrentlyInFreeTrial()
            if !inTrial {
                // FIXED — genuinely paying subscribers skip cap
                // enforcement (correct, caps don't apply to them), but
                // this branch previously skipped ALL Firestore writes
                // too, meaning dailyMessageDate never updated for this
                // entire user segment. Every other system depending on
                // that field (new-day greeting, streak reminder) read
                // it as permanently stale for subscribers. Still no
                // caps here — just record the date, decoupled from
                // cap-checking entirely.
                if let uid {
                    await conversationService.recordDailyMessageDateOnly(uid: uid)
                }
                return true
            }
        }

        guard let uid else { return true } // no session yet — fail open

        let deviceID = DeviceIdentifierService.getOrCreateDeviceID()

        // Check both caps. Order doesn't matter much here, but checking
        // device first avoids an unnecessary account-level write if the
        // device is already at its limit.
        let deviceResult = await conversationService.checkAndIncrementDeviceMessageCount(
            deviceID: deviceID,
            dailyCap: dailyMessageCap
        )

        guard deviceResult.isAllowed else {
            Superwall.shared.register(placement: "message_limit_reached")
            return false
        }

        let accountResult = await conversationService.checkAndIncrementDailyMessageCount(
            uid: uid,
            dailyCap: dailyMessageCap
        )

        if !accountResult.isAllowed {
            Superwall.shared.register(placement: "message_limit_reached")
        }

        return accountResult.isAllowed
    }

    // MARK: - Proactive message injection
    /// Called when the user returns after a genuine period of inactivity
    /// and Onyx has something waiting — inserts it as if Onyx spoke first
    /// while they were away, and persists it to Firestore like any other
    /// Onyx message so it shows up correctly in history afterward.
    func injectProactiveMessage(_ text: String) {
        guard let uid else { return }
        let message = ChatMessage(text: text, time: timestamp(), isUser: false)
        messages.append(message)
        Task {
            try? await conversationService.save(message: message, uid: uid)
        }
    }

    // MARK: - Error helpers
    private func emitError(_ message: String) {
        NotificationCenter.default.post(name: .voiceError, object: message)
    }

    private func triggerErrorState() {
        errorRevertWorkItem?.cancel()
        voiceState = .errored

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.voiceState == .errored else { return }
            self.voiceState = .idle
        }
        errorRevertWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    // MARK: - Error copy
    private let apiFailureLines = [
        "That didn't go through. Try again.",
        "Something's off on my end. Say that again.",
        "Lost that one. One more time.",
        "Didn't land. Try again.",
        "That got nowhere. Try again."
    ]
    private let speechFailureLines = [
        "Can't talk right now. Read it instead.",
        "My voice gave out. Text will have to do.",
        "Not speaking today apparently. Check the chat.",
        "Audio's down. You're reading this one."
    ]
    private let emptyReplyLines = [
        "…I forgot what I was about to say.",
        "Give me a second. My brain lagged.",
        "That was almost a thought.",
        "I had it. It's gone now.",
        "Processing… never mind."
    ]

    // MARK: - Text mode send
    func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lastSendWasVoice = false

        Task {
            // Check the gate BEFORE appending anything — if blocked, the
            // paywall shows and nothing about this message ever appears
            // in the chat, rather than showing the user's text with no
            // reply and a paywall popping up over it (confusing).
            guard await canSendMessage() else { return }

            let userMessage = ChatMessage(text: trimmed, time: timestamp(), isUser: true)
            messages.append(userMessage)
            isLoading = true

            do {
                let reply = try await service.send(
                    messages: apiHistory,
                    userName: userName,
                    streakCount: streakCount,
                    activeMemories: activeMemories
                )
                let (cleanedText, isNotable) = extractNotableFlag(cleanReply(reply))
                let onyxMessage = ChatMessage(text: cleanedText, time: timestamp(), isUser: false, isNotable: isNotable)
                messages.append(onyxMessage)
                markFirstMessageSentIfNeeded()

                // Persist both to Firestore
                if let uid {
                    await conversationService.savePair(userMessage: userMessage, onyxReply: onyxMessage, uid: uid)
                    await conversationService.recordMessageSent(uid: uid)
                    if isNotable {
                        await conversationService.recordNotableMoment(cleanedText, uid: uid)
                    }
                }
            } catch {
                let fallback     = apiFailureLines.randomElement()!
                let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                messages.append(errorMessage)
                triggerErrorState()
                if let uid { try? await conversationService.save(message: errorMessage, uid: uid) }
            }
            isLoading = false
        }
    }

    // MARK: - Voice mode send
    func sendVoice(transcript: String) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lastSendWasVoice = true

        Task {
            guard await canSendMessage() else { return }

            let userMessage = ChatMessage(text: trimmed, time: timestamp(), isUser: true)
            messages.append(userMessage)
            isLoading = true

            do {
                let reply      = try await service.send(
                    messages: apiHistory,
                    userName: userName,
                    streakCount: streakCount,
                    activeMemories: activeMemories
                )
                let (finalReply, isNotable) = extractNotableFlag(
                    cleanReply(reply.trimmingCharacters(in: .whitespacesAndNewlines))
                )

                // isLoading stays true through audio generation too — not
                // released right after the text reply arrives. Voice
                // generation is now a real network call (cloud TTS), so
                // releasing isLoading early left a gap where neither
                // isLoading nor isSpeaking was true, which fell back to
                // idle — the exact "flashes back to idle" bug between
                // thinking and speaking. Now it stays true until
                // speakOrFallback has actually started playback (at
                // which point isSpeaking picks up seamlessly instead).

                if finalReply.isEmpty {
                    let fallback     = emptyReplyLines.randomElement()!
                    let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                    lastVoiceReply   = fallback
                    // Empty reply is a quirk, not a failure — don't show the error glyph.
                    // Just speak the fallback line and move on.
                    emitError(fallback)

                    // FIXED — save now happens BEFORE playback, not
                    // after. Previously this waited for speakOrFallback
                    // (the full TTS network call plus entire audio
                    // playback duration) to complete before ever saving
                    // to Firestore — a window that could be many
                    // seconds long. If the app was backgrounded or
                    // interrupted anywhere in that window, the save
                    // simply never happened, even though the message
                    // had already fully appeared and been heard. Text
                    // messages never had this exposure, since they save
                    // immediately after generating the reply — voice
                    // now matches that same discipline.
                    if let uid { await conversationService.savePair(userMessage: userMessage, onyxReply: errorMessage, uid: uid) }

                    await speakOrFallback(fallback, addToHistory: true)
                    isLoading = false
                } else {
                    let onyxMessage = ChatMessage(text: finalReply, time: timestamp(), isUser: false, isNotable: isNotable)
                    messages.append(onyxMessage)
                    markFirstMessageSentIfNeeded()
                    lastVoiceReply  = finalReply

                    // FIXED — same reasoning as above: save immediately,
                    // before the lengthy playback window, not after.
                    if let uid {
                        await conversationService.savePair(userMessage: userMessage, onyxReply: onyxMessage, uid: uid)
                        await conversationService.recordMessageSent(uid: uid)
                        if isNotable {
                            await conversationService.recordNotableMoment(finalReply, uid: uid)
                        }
                    }

                    await speakOrFallback(finalReply, addToHistory: false)
                    isLoading = false
                }

            } catch {
                isLoading = false
                let fallback     = apiFailureLines.randomElement()!
                let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                lastVoiceReply   = fallback
                triggerErrorState()
                emitError(fallback)
                // FIXED — same reasoning as above: save before playback.
                if let uid { await conversationService.savePair(userMessage: userMessage, onyxReply: errorMessage, uid: uid) }
                await speakOrFallback(fallback, addToHistory: true)
            }
        }
    }

    // MARK: - Speech output
    private func speakOrFallback(_ text: String, addToHistory: Bool) async {
        if addToHistory {
            messages.append(ChatMessage(text: text, time: timestamp(), isUser: false))
        }

        let formatted = SpeechFormatter.format(text)
        let isSubscribed = await isGenuinelySubscribedForVoice()

        do {
            try await voiceOutput.speak(formatted, isSubscribed: isSubscribed)
        } catch {
            // Cloud TTS call failed (network issue, Cloud Function error,
            // etc.) — same fallback UX as before, just reached via a
            // caught error now instead of a synchronous canSpeak check,
            // since voice generation is a real network call now.
            let fallback = speechFailureLines.randomElement()!
            triggerErrorState()
            emitError(fallback)
        }
    }
}
*/
/*
import Foundation
import Combine
import SuperwallKit
import StoreKit
import FirebaseFirestore

@MainActor
final class ChatViewModel: ObservableObject {

    @Published var messages: [ChatMessage] = []
    @Published var isLoading: Bool = false
    @Published var isListening = false
    @Published var isSpeaking = false
    @Published var isLoadingHistory = false

    @Published var lastVoiceReply: String?
    @Published var voiceState: VoiceState = .idle

    private let service             = APIService()
    private let conversationService = ConversationService()
    private let memoriesService     = MemoriesService()
    @Published var voiceOutput      = VoiceOutputManager()
    private var cancellables        = Set<AnyCancellable>()
    private var errorRevertWorkItem: DispatchWorkItem?

    // Injected from HomeView so Onyx knows who it's talking to.
    var userName: String = ""

    // Injected from HomeView, same pattern as userName — gives regular
    // conversation the same context (streak, active memories) that the
    // proactive-message system already has, so this feels like one
    // coherent system rather than context only existing for check-ins.
    var streakCount: Int = 0
    var activeMemories: [String] = []

    // Holds a transcript specifically from the voice-edit flow — set
    // when the user taps the edit button during recording, consumed by
    // ChatView on appear to pre-fill its input field. Distinct from the
    // normal record-and-send-directly flow, which never navigates and
    // doesn't use this at all.
    @Published var pendingVoiceTranscript: String? = nil

    // True only when the most recent send went through sendVoice(),
    // not the plain text send() — gates whether HomeInputRow should
    // automatically reopen the mic once Onyx finishes speaking. A text
    // message getting a reply shouldn't suddenly pop the mic open;
    // only a genuine ongoing voice exchange should keep flowing.
    @Published var lastSendWasVoice = false

    // Defaults to true (fail-closed) — only explicitly set false by
    // HomeView when the real Firestore value confirms this is a
    // genuinely first-time user. This way, if the flag somehow fails
    // to load, a returning user never incorrectly sees the new-user
    // suggested-questions empty state.
    @Published var hasSentFirstMessage: Bool = true

    private var uid: String?

    // MARK: - Paywall gating
    // Free users get 15 messages/day — enough for one genuine, satisfying
    // conversation, not enough to replace the reason to come back tomorrow.
    // Subscribers (checked via the "pro" entitlement) skip this entirely.
    private let dailyMessageCap = 15

    // MARK: - API history (rolling window — last 20 messages only)
    // Caps context sent to DeepSeek to control token costs while keeping
    // Onyx's memory of recent conversation intact.
    private var apiHistory: [APIMessage] {
        messages.suffix(20).map {
            APIMessage(role: $0.isUser ? "user" : "assistant", content: $0.text)
        }
    }

    init() {
        voiceOutput.$isSpeaking
            .receive(on: DispatchQueue.main)
            .assign(to: &$isSpeaking)
    }

    // MARK: - Session setup
    /// Call this from HomeView.onAppear (or ChatView.onAppear) once auth
    /// is confirmed. Loads message history from Firestore so Onyx
    /// remembers previous conversations across sessions.
    func setupSession(uid: String) {
        guard self.uid != uid else { return } // already loaded for this user
        self.uid = uid
        Task { await loadHistory() }
    }

    /// FIXES the memory-staleness bug — previously activeMemories was
    /// fetched exactly once, in HomeView.onAppear, and never refreshed
    /// for the rest of the app session. That meant resolved/updated
    /// memories from a consolidation run mid-session, or from a manual
    /// resolve/forget action in MemoriesCard, never actually reached
    /// the live conversation until the app was fully relaunched. Call
    /// this whenever the underlying memory data might have changed —
    /// on session setup, and again after any consolidation run.
    func refreshMemories() async {
        guard let uid else { return }
        activeMemories = await memoriesService.fetchActiveMemories(uid: uid).map { $0.content }
    }

    // MARK: - Clear actions
    /// Three separate granular actions, all genuinely destructive and
    /// irreversible — confirmation happens in ChatView before any of
    /// these are ever called, these methods just execute once the user
    /// has already confirmed.
    func clearChatOnly() async {
        guard let uid else { return }
        await conversationService.deleteAllMessages(uid: uid)
        messages = []
    }

    func clearMemoryOnly() async {
        guard let uid else { return }
        await memoriesService.deleteAll(uid: uid)
        activeMemories = []
    }

    func clearConversationAndMemory() async {
        guard let uid else { return }
        await conversationService.deleteAllMessages(uid: uid)
        await memoriesService.deleteAll(uid: uid)
        messages = []
        activeMemories = []
    }

    /// Single-message deletion for the bubble long-press interaction.
    /// Removes locally first for an immediate, responsive feel, then
    /// deletes from Firestore in the background.
    func deleteMessage(_ message: ChatMessage) {
        guard let uid else { return }
        messages.removeAll { $0.id == message.id }
        Task { await conversationService.deleteMessage(messageId: message.id, uid: uid) }
    }

    // MARK: - Pinning
    // Capped deliberately small — pinning is for a handful of
    // genuinely meaningful messages, not a second history mechanism.
    // When the cap is hit, the new pin is rejected and a banner
    // message is set for ChatView to show, rather than silently
    // replacing the oldest pin — the whole point of pinning is "I
    // decided this matters," so quietly dropping an existing pin
    // without the user's say would undermine that.
    private let maxPinnedMessages = 5

    @Published var pinLimitBannerMessage: String? = nil

    var pinnedMessages: [ChatMessage] {
        messages.filter { $0.isPinned }
    }

    func togglePin(_ message: ChatMessage) {
        guard let uid, let index = messages.firstIndex(where: { $0.id == message.id }) else { return }

        if messages[index].isPinned {
            messages[index].isPinned = false
            Task { await conversationService.setPinned(false, messageId: message.id, uid: uid) }
        } else {
            guard pinnedMessages.count < maxPinnedMessages else {
                pinLimitBannerMessage = "already got \(maxPinnedMessages) pinned, unpin one first"
                return
            }
            messages[index].isPinned = true
            Task { await conversationService.setPinned(true, messageId: message.id, uid: uid) }
        }
    }

    // MARK: - First-message tracking
    /// Called after a successful send — a no-op if the flag is already
    /// true, so this only ever writes to Firestore once, on someone's
    /// genuine first-ever message.
    private func markFirstMessageSentIfNeeded() {
        guard !hasSentFirstMessage, let uid else { return }
        hasSentFirstMessage = true
        Task {
            try? await Firestore.firestore().collection("users").document(uid)
                .updateData(["has_sent_first_message": true])
        }
    }

    private func loadHistory() async {
        guard let uid else { return }
        isLoadingHistory = true
        do {
            let history = try await conversationService.loadHistory(uid: uid, limit: 60)
            // Only populate if messages is empty — don't overwrite any
            // messages that arrived while history was loading.
            if messages.isEmpty {
                messages = history
            }
        } catch {
            print("⚠️ loadHistory error")
        }
        isLoadingHistory = false
    }

    // MARK: - Timestamp
    private func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: Date())
    }

    // Strips em dashes / en dashes / dash-punctuation from Onyx's replies
    // before they ever reach the chat bubble or get saved to Firestore.
    // The system prompt asks the model not to use these, but LLMs have a
    // strong learned habit of reaching for them regardless — this backstop
    // catches every variant so none of them ever show up visually.
    private func cleanReply(_ text: String) -> String {
        var output = text

        // Em dash and en dash, with or without surrounding spaces
        output = output.replacingOccurrences(of: " — ", with: ", ")
        output = output.replacingOccurrences(of: "—", with: ", ")
        output = output.replacingOccurrences(of: " – ", with: ", ")
        output = output.replacingOccurrences(of: "–", with: ", ")

        // Double hyphen used as a dash substitute
        output = output.replacingOccurrences(of: " -- ", with: ", ")
        output = output.replacingOccurrences(of: "--", with: ", ")

        // Single hyphen used as a dash (surrounded by spaces, not a
        // hyphenated word like "well-known" which has no spaces around it)
        output = output.replacingOccurrences(
            of: #"\s+-\s+"#,
            with: ", ",
            options: .regularExpression
        )

        // Clean up any double commas or comma-space artifacts left behind
        output = output.replacingOccurrences(of: ",,", with: ",")
        output = output.replacingOccurrences(of: ", ,", with: ",")

        // Backstop for paragraph breaks — the system prompt asks the
        // model to keep replies as one continuous flow even when
        // combining a reaction with a follow-up, but LLMs don't follow
        // every instruction perfectly every time. Any run of multiple
        // newlines (a visual paragraph break) gets collapsed to a
        // single space, the same "ask nicely in the prompt, AND
        // guarantee it in code" pattern already used for dashes above.
        // This is specifically for what's SEEN in the chat bubble —
        // SpeechFormatter already handles this separately for voice.
        output = output.replacingOccurrences(
            of: #"\n\s*\n+"#,
            with: " ",
            options: .regularExpression
        )
        output = output.replacingOccurrences(of: "\n", with: " ")

        // Collapse any resulting double spaces from the above
        output = output.replacingOccurrences(
            of: #" {2,}"#,
            with: " ",
            options: .regularExpression
        )

        return output
    }

    /// Detects the hidden |||NOTABLE||| marker the model appends to
    /// emotionally significant replies, strips it out, and returns both
    /// the clean text and whether it was flagged. Never shown to the user.
    private func extractNotableFlag(_ text: String) -> (text: String, isNotable: Bool) {
        let marker = "|||NOTABLE|||"
        if text.contains(marker) {
            let stripped = text.replacingOccurrences(of: marker, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (stripped, true)
        }
        return (text, false)
    }

    func setListening(_ value: Bool) { isListening = value }

    // MARK: - Paywall gating
    /// Checks StoreKit 2 directly for whether the current active
    /// subscription is still in its introductory (free trial) period.
    /// Superwall's subscriptionStatus alone can't distinguish this — it
    /// shows .active for both a trialing user and a genuinely paying
    /// one, but we deliberately want the daily cap to still apply
    /// during the trial to avoid a heavy user running up real API
    /// costs for free before cancelling right before being charged.
    private func isCurrentlyInFreeTrial() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.offerType == .introductory {
                return true
            }
        }
        return false
    }

    /// Whether the user should get the premium Chirp 3: HD voice
    /// (genuinely paying subscribers) versus Neural2 (free and trial
    /// users alike, matching the free/trial tier plan). Reuses the
    /// exact same trial-detection logic as the message cap, so voice
    /// tier and message-cap enforcement never disagree about whether
    /// someone is "genuinely" subscribed.
    private func isGenuinelySubscribedForVoice() async -> Bool {
        guard case .active(let entitlements) = Superwall.shared.subscriptionStatus,
              entitlements.contains(where: { $0.id == "pro" })
        else { return false }

        return !(await isCurrentlyInFreeTrial())
    }

    /// Checks whether this message is allowed to send.
    ///
    /// - Genuinely paying subscribers (active entitlement, NOT currently
    ///   in the free trial period) skip both caps entirely.
    /// - Everyone else gets checked against TWO independent caps: one
    ///   tied to their account, one tied to their physical device
    ///   (via Keychain-persisted ID). Both must have room for the
    ///   message to send — this closes the gap where someone creates a
    ///   fresh throwaway account specifically to reset their allowance,
    ///   since the device-level count doesn't reset just because the
    ///   account did.
    ///
    /// If either cap is hit, presents the paywall via Superwall and
    /// returns false — caller should not proceed with sending.
    private func canSendMessage() async -> Bool {
        if case .active(let entitlements) = Superwall.shared.subscriptionStatus,
           entitlements.contains(where: { $0.id == "pro" }) {

            let inTrial = await isCurrentlyInFreeTrial()
            if !inTrial {
                // Genuinely paying — no caps, no Firestore writes needed.
                return true
            }
        }

        guard let uid else { return true } // no session yet — fail open

        let deviceID = DeviceIdentifierService.getOrCreateDeviceID()

        // Check both caps. Order doesn't matter much here, but checking
        // device first avoids an unnecessary account-level write if the
        // device is already at its limit.
        let deviceResult = await conversationService.checkAndIncrementDeviceMessageCount(
            deviceID: deviceID,
            dailyCap: dailyMessageCap
        )

        guard deviceResult.isAllowed else {
            Superwall.shared.register(placement: "message_limit_reached")
            return false
        }

        let accountResult = await conversationService.checkAndIncrementDailyMessageCount(
            uid: uid,
            dailyCap: dailyMessageCap
        )

        if !accountResult.isAllowed {
            Superwall.shared.register(placement: "message_limit_reached")
        }

        return accountResult.isAllowed
    }

    // MARK: - Proactive message injection
    /// Called when the user returns after a genuine period of inactivity
    /// and Onyx has something waiting — inserts it as if Onyx spoke first
    /// while they were away, and persists it to Firestore like any other
    /// Onyx message so it shows up correctly in history afterward.
    func injectProactiveMessage(_ text: String) {
        guard let uid else { return }
        let message = ChatMessage(text: text, time: timestamp(), isUser: false)
        messages.append(message)
        Task {
            try? await conversationService.save(message: message, uid: uid)
        }
    }

    // MARK: - Error helpers
    private func emitError(_ message: String) {
        NotificationCenter.default.post(name: .voiceError, object: message)
    }

    private func triggerErrorState() {
        errorRevertWorkItem?.cancel()
        voiceState = .errored

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.voiceState == .errored else { return }
            self.voiceState = .idle
        }
        errorRevertWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    // MARK: - Error copy
    private let apiFailureLines = [
        "That didn't go through. Try again.",
        "Something's off on my end. Say that again.",
        "Lost that one. One more time.",
        "Didn't land. Try again.",
        "That got nowhere. Try again."
    ]
    private let speechFailureLines = [
        "Can't talk right now. Read it instead.",
        "My voice gave out. Text will have to do.",
        "Not speaking today apparently. Check the chat.",
        "Audio's down. You're reading this one."
    ]
    private let emptyReplyLines = [
        "…I forgot what I was about to say.",
        "Give me a second. My brain lagged.",
        "That was almost a thought.",
        "I had it. It's gone now.",
        "Processing… never mind."
    ]

    // MARK: - Text mode send
    func send(text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lastSendWasVoice = false

        Task {
            // Check the gate BEFORE appending anything — if blocked, the
            // paywall shows and nothing about this message ever appears
            // in the chat, rather than showing the user's text with no
            // reply and a paywall popping up over it (confusing).
            guard await canSendMessage() else { return }

            let userMessage = ChatMessage(text: trimmed, time: timestamp(), isUser: true)
            messages.append(userMessage)
            isLoading = true

            do {
                let reply = try await service.send(
                    messages: apiHistory,
                    userName: userName,
                    streakCount: streakCount,
                    activeMemories: activeMemories
                )
                let (cleanedText, isNotable) = extractNotableFlag(cleanReply(reply))
                let onyxMessage = ChatMessage(text: cleanedText, time: timestamp(), isUser: false, isNotable: isNotable)
                messages.append(onyxMessage)
                markFirstMessageSentIfNeeded()

                // Persist both to Firestore
                if let uid {
                    await conversationService.savePair(userMessage: userMessage, onyxReply: onyxMessage, uid: uid)
                    await conversationService.recordMessageSent(uid: uid)
                    if isNotable {
                        await conversationService.recordNotableMoment(cleanedText, uid: uid)
                    }
                }
            } catch {
                let fallback     = apiFailureLines.randomElement()!
                let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                messages.append(errorMessage)
                triggerErrorState()
                if let uid { try? await conversationService.save(message: errorMessage, uid: uid) }
            }
            isLoading = false
        }
    }

    // MARK: - Voice mode send
    func sendVoice(transcript: String) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        lastSendWasVoice = true

        Task {
            guard await canSendMessage() else { return }

            let userMessage = ChatMessage(text: trimmed, time: timestamp(), isUser: true)
            messages.append(userMessage)
            isLoading = true

            do {
                let reply      = try await service.send(
                    messages: apiHistory,
                    userName: userName,
                    streakCount: streakCount,
                    activeMemories: activeMemories
                )
                let (finalReply, isNotable) = extractNotableFlag(
                    cleanReply(reply.trimmingCharacters(in: .whitespacesAndNewlines))
                )

                // isLoading stays true through audio generation too — not
                // released right after the text reply arrives. Voice
                // generation is now a real network call (cloud TTS), so
                // releasing isLoading early left a gap where neither
                // isLoading nor isSpeaking was true, which fell back to
                // idle — the exact "flashes back to idle" bug between
                // thinking and speaking. Now it stays true until
                // speakOrFallback has actually started playback (at
                // which point isSpeaking picks up seamlessly instead).

                if finalReply.isEmpty {
                    let fallback     = emptyReplyLines.randomElement()!
                    let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                    lastVoiceReply   = fallback
                    // Empty reply is a quirk, not a failure — don't show the error glyph.
                    // Just speak the fallback line and move on.
                    emitError(fallback)

                    // FIXED — save now happens BEFORE playback, not
                    // after. Previously this waited for speakOrFallback
                    // (the full TTS network call plus entire audio
                    // playback duration) to complete before ever saving
                    // to Firestore — a window that could be many
                    // seconds long. If the app was backgrounded or
                    // interrupted anywhere in that window, the save
                    // simply never happened, even though the message
                    // had already fully appeared and been heard. Text
                    // messages never had this exposure, since they save
                    // immediately after generating the reply — voice
                    // now matches that same discipline.
                    if let uid { await conversationService.savePair(userMessage: userMessage, onyxReply: errorMessage, uid: uid) }

                    await speakOrFallback(fallback, addToHistory: true)
                    isLoading = false
                } else {
                    let onyxMessage = ChatMessage(text: finalReply, time: timestamp(), isUser: false, isNotable: isNotable)
                    messages.append(onyxMessage)
                    markFirstMessageSentIfNeeded()
                    lastVoiceReply  = finalReply

                    // FIXED — same reasoning as above: save immediately,
                    // before the lengthy playback window, not after.
                    if let uid {
                        await conversationService.savePair(userMessage: userMessage, onyxReply: onyxMessage, uid: uid)
                        await conversationService.recordMessageSent(uid: uid)
                        if isNotable {
                            await conversationService.recordNotableMoment(finalReply, uid: uid)
                        }
                    }

                    await speakOrFallback(finalReply, addToHistory: false)
                    isLoading = false
                }

            } catch {
                isLoading = false
                let fallback     = apiFailureLines.randomElement()!
                let errorMessage = ChatMessage(text: fallback, time: timestamp(), isUser: false)
                lastVoiceReply   = fallback
                triggerErrorState()
                emitError(fallback)
                // FIXED — same reasoning as above: save before playback.
                if let uid { await conversationService.savePair(userMessage: userMessage, onyxReply: errorMessage, uid: uid) }
                await speakOrFallback(fallback, addToHistory: true)
            }
        }
    }

    // MARK: - Speech output
    private func speakOrFallback(_ text: String, addToHistory: Bool) async {
        if addToHistory {
            messages.append(ChatMessage(text: text, time: timestamp(), isUser: false))
        }

        let formatted = SpeechFormatter.format(text)
        let isSubscribed = await isGenuinelySubscribedForVoice()

        do {
            try await voiceOutput.speak(formatted, isSubscribed: isSubscribed)
        } catch {
            // Cloud TTS call failed (network issue, Cloud Function error,
            // etc.) — same fallback UX as before, just reached via a
            // caught error now instead of a synchronous canSpeak check,
            // since voice generation is a real network call now.
            let fallback = speechFailureLines.randomElement()!
            triggerErrorState()
            emitError(fallback)
        }
    }
}
*/
