//
//  UserSettings.swift
//  Onyx
//
//  Created on 2026/06/17.
//

import Foundation
import Combine

@MainActor
final class UserSettings: ObservableObject {

    /// What Onyx calls the user — set during onboarding, synced from Firestore.
    @Published var displayName: String {
        didSet { UserDefaults.standard.set(displayName, forKey: "displayName") }
    }

    /// What the user calls Onyx — shown in HomeView, ChatView nav bar.
    /// Synced from Firestore on sign-in, editable in Settings.
    @Published var nickname: String {
        didSet { UserDefaults.standard.set(nickname, forKey: "nickname") }
    }

    @Published var notifyDaily: Bool {
        didSet { UserDefaults.standard.set(notifyDaily, forKey: "notifyDaily") }
    }

    @Published var notifyStreak: Bool {
        didSet { UserDefaults.standard.set(notifyStreak, forKey: "notifyStreak") }
    }

    init() {
        self.displayName = UserDefaults.standard.string(forKey: "displayName") ?? ""
        self.nickname    = UserDefaults.standard.string(forKey: "nickname")    ?? "Nyx"

        self.notifyDaily    = UserDefaults.standard.object(forKey: "notifyDaily")    as? Bool ?? false
        self.notifyStreak   = UserDefaults.standard.object(forKey: "notifyStreak")   as? Bool ?? false
    }
}
