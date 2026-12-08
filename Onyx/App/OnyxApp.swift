//
//  OnyxApp.swift
//  Onyx
//
//  Created on 2026/06/13.
//

import SwiftUI
import FirebaseCore
import GoogleSignIn
import UserNotifications
import SuperwallKit

@main
struct OnyxApp: App {
    private let servicesConfigured: Bool

    init() {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "SuperwallPublicKey") as? String,
              !key.isEmpty,
              let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              let options = FirebaseOptions(contentsOfFile: path),
              options.bundleID == Bundle.main.bundleIdentifier else {
            servicesConfigured = false
            return
        }
        servicesConfigured = true
        FirebaseApp.configure(options: options)
        Superwall.configure(apiKey: key)
        // Register the notification delegate so tapping the proactive
        // check-in notification can navigate straight to ChatView rather
        // than just opening to whatever screen the app defaults to.
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            if servicesConfigured {
                ConfiguredOnyxView()
            } else {
                Text("Add your development configuration to run Onyx. See Getting Started in the README.")
                    .padding()
            }
        }
    }
}

private struct ConfiguredOnyxView: View {
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var settings      = UserSettings()

    var body: some View {
        ContentView()
            .environmentObject(authViewModel)
            .environmentObject(settings)
            .onOpenURL { url in
                GIDSignIn.sharedInstance.handle(url)
            }
    }
}
