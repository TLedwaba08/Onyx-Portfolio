//
//  TermsCard.swift
//  Onyx
//
//  Created on 2026/09/20.
//

import SwiftUI

// MARK: - Terms Card
// Shown from LandingView when "view terms" is tapped — the full detail
// behind the checkbox, presented as a card rather than a mandatory
// onboarding screen. Reading it is optional; the checkbox itself is
// what actually records consent. Same visual family as
// MemoriesCard/PinnedMessagesCard/StreakDetailCard — same flat VStack
// shell, same header row, same dismiss animation — so it reads as part
// of the same design language rather than a foreign legal-document popup.
struct TermsCard: View {
    var onDismiss: () -> Void = {}

    @State private var cardVisible = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("terms")
                        .font(.system(size: 15, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.7))
                    Spacer()
                    GlassIconButton(systemName: "xmark", size: 28, iconSize: 12, iconWeight: .medium, iconOpacity: 0.4) {
                        dismiss()
                    }
                }

                Text("your messages go to DeepSeek")
                    .font(.system(size: 16, weight: .light, design: .monospaced))
                    .kerning(1)
                    .foregroundColor(Color.white.opacity(0.7))

                Text("Onyx can include your chosen name, local time, streak and saved memories with your messages. Spoken replies send text to Google Cloud.")
                    .font(.system(size: 13, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxMuted)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Deleting your account removes your sign-in and profile. Saved messages and memories can remain in Firestore.")
                    .font(.system(size: 13, weight: .light, design: .monospaced))
                    .foregroundColor(Color.onyxMuted)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(22)
            .onyxGlassBackground(in: RoundedRectangle(cornerRadius: 26), interactive: false)
            .padding(.horizontal, 24)
            .scaleEffect(cardVisible ? 1 : 0.92)
            .opacity(cardVisible ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                cardVisible = true
            }
        }
    }

    private func dismiss() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            cardVisible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            onDismiss()
        }
    }
}

#Preview {
    ZStack {
        Color.onyxBG.ignoresSafeArea()
        TermsCard()
    }
}
