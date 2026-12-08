//
//  ProfileView.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI
import FirebaseFirestore
import FirebaseAuth

// MARK: - Profile View
struct ProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var authViewModel: AuthViewModel
    @EnvironmentObject var settings: UserSettings

    @State private var displayName       = ""
    @State private var isEditingName     = false
    @State private var showDeleteConfirm = false
    @State private var showDeleteFinal   = false
    @State private var isDeleting        = false
    @State private var deleteError: String?

    private var email: String {
        authViewModel.currentUser?.email ?? "—"
    }

    var body: some View {
        ZStack {
            Color.onyxBG.ignoresSafeArea()

            VStack(spacing: 0) {
                SettingsNavBar(dismiss: dismiss, title: "Profile")

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 28) {
                        IdentityHeader(displayName: displayName)

                        AccountDetailsSection(
                            displayName:   $displayName,
                            email:         email,
                            isEditingName: $isEditingName
                        )

                        DangerSection(showConfirm: $showDeleteConfirm)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 28)
                    .padding(.bottom, 60)
                }
            }

            if showDeleteConfirm {
                DeleteConfirmOverlay(
                    showConfirm: $showDeleteConfirm,
                    showFinal:   $showDeleteFinal,
                    isDeleting:  $isDeleting,
                    onConfirm: {
                        Task { await deleteAccount() }
                    }
                )
            }

            if showDeleteFinal {
                DeleteFinalOverlay(showFinal: $showDeleteFinal) {
                    // Account deleted — sign out and let ContentView
                    // route back to onboarding automatically.
                    authViewModel.signOut()
                }
            }

            if let error = deleteError {
                VStack {
                    TopBanner(text: error)
                        .padding(.top, 56)
                    Spacer()
                }
                .zIndex(999)
                .transition(.move(edge: .top).combined(with: .opacity))
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        withAnimation { deleteError = nil }
                    }
                }
            }
        }
        .navigationBarHidden(true)
        .preferredColorScheme(.dark)
        .swipeBackEnabled()
        .onAppear {
            // Seed local state from the authenticated user on first appear.
            // Using @State rather than a computed var means edits actually
            // write somewhere and don't get discarded immediately.
            displayName = authViewModel.currentUser?.yourName ?? ""
        }
        .onChange(of: displayName) { _, newValue in
            // Persist to Firestore and local UserSettings whenever the name changes.
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            authViewModel.currentUser?.yourName = trimmed
            settings.displayName = trimmed
            Task {
                guard let uid = authViewModel.userSession?.uid else { return }
                try? await Firestore.firestore()
                    .collection("users")
                    .document(uid)
                    .updateData(["your_name": trimmed])
            }
        }
    }

    // MARK: - Delete account
    private func deleteAccount() async {
        isDeleting = true
        do {
            try await authViewModel.deleteAccount()
            showDeleteConfirm = false
            showDeleteFinal   = true
        } catch {
            showDeleteConfirm = false
            deleteError = "Couldn't delete account. Try again."
        }
        isDeleting = false
    }
}

// MARK: - Identity Header
private struct IdentityHeader: View {
    let displayName: String

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 1))
                Image(systemName: "person.fill")
                    .font(.system(size: 34))
                    .foregroundColor(Color.white.opacity(0.15))
            }
            .frame(width: 80, height: 80)

            Text(displayName)
                .font(.custom("Georgia", size: 18))
                .kerning(2)
                .foregroundColor(Color.white.opacity(0.75))
        }
    }
}

// MARK: - Delete Confirm Overlay (step 1)
private struct DeleteConfirmOverlay: View {
    @Binding var showConfirm: Bool
    @Binding var showFinal:   Bool
    @Binding var isDeleting:  Bool
    var onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.75)
                .ignoresSafeArea()
                .onTapGesture { if !isDeleting { showConfirm = false } }

            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Text("Delete Account?")
                        .font(.custom("Georgia", size: 18))
                        .kerning(1)
                        .foregroundColor(Color.white.opacity(0.85))

                    Text("This permanently removes your sign-in account and profile. Saved messages and memories can remain in Firestore.")
                        .font(.system(size: 11, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.4))
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                }

                VStack(spacing: 10) {
                    Button {
                        onConfirm()
                    } label: {
                        HStack(spacing: 8) {
                            if isDeleting {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .red))
                                    .scaleEffect(0.75)
                            }
                            Text(isDeleting ? "Deleting…" : "Yes, delete my account")
                                .font(.system(size: 12, weight: .light, design: .monospaced))
                                .foregroundColor(Color.red.opacity(0.7))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.red.opacity(0.08))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.red.opacity(0.2), lineWidth: 1))
                        .cornerRadius(14)
                    }
                    .disabled(isDeleting)

                    Button { showConfirm = false } label: {
                        Text("Cancel")
                            .font(.system(size: 12, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(isDeleting ? 0.15 : 0.35))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.04))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.08), lineWidth: 1))
                            .cornerRadius(14)
                    }
                    .disabled(isDeleting)
                }
            }
            .padding(28)
            .background(Color(hex: "#111111"))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .cornerRadius(24)
            .padding(.horizontal, 32)
        }
    }
}

// MARK: - Delete Final Overlay (step 2 — Apple requirement)
private struct DeleteFinalOverlay: View {
    @Binding var showFinal: Bool
    var onDone: () -> Void

    @State private var opacity: Double = 0
    @State private var lineVisible     = false

    // Onyx gets the last word — dry, unbothered, in character.
    private let farewellLines = [
        "gone. see you never.",
        "signing off. don't miss me.",
        "noted. signing off.",
        "deleted. that was easy.",
    ]

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
                .opacity(opacity)

            VStack(spacing: 16) {
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .ultraLight))
                    .foregroundColor(Color.white.opacity(0.25))

                if lineVisible {
                    Text(farewellLines.randomElement()!)
                        .font(.system(size: 13, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.45))
                        .transition(.opacity)
                }
            }
        }
        .onAppear {
            withAnimation(.easeIn(duration: 0.3)) { opacity = 1 }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                withAnimation(.easeIn(duration: 0.3)) { lineVisible = true }
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                withAnimation(.easeOut(duration: 0.4)) { opacity = 0 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    showFinal = false
                    onDone()
                }
            }
        }
    }
}

#Preview {
    ProfileView()
        .environmentObject(AuthViewModel())
        .environmentObject(UserSettings())
}
