//
//  ChatNavBar.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Nav Bar
struct ChatNavBar: View {
    let dismiss: DismissAction
    var onMemoriesTap: () -> Void = {}
    var onPinnedTap: () -> Void = {}
    var onClearChat: () -> Void = {}
    var onClearMemory: () -> Void = {}
    var onClearBoth: () -> Void = {}
    @EnvironmentObject var settings: UserSettings

    var body: some View {
        HStack(spacing: 8) {
            // Back arrow — now the reusable GlassIconButton component.
            GlassIconButton(systemName: "chevron.left") {
                dismiss()
            }

            // Default avatar
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 1))
                Image(systemName: "person.fill")
                    .font(.system(size: 18))
                    .foregroundColor(Color.white.opacity(0.15))
            }
            .frame(width: 46, height: 46)
            .padding(.leading, 6)

            // Nickname
            Text(settings.nickname)
                .font(.custom("Georgia", size: 18))
                .kerning(2)
                .foregroundColor(Color.white.opacity(0.75))
                .padding(.leading, 2)

            Spacer()

            // Two icons now instead of three: one menu covering both
            // "view" actions (memories, pinned), one for "clear"
            // actions — trash icon communicates its purpose at a
            // glance, unlike a generic ellipsis. Chosen over a tab
            // switcher inside one shared card, since a menu with
            // clearly labeled destinations reaches either one in the
            // same single tap, whereas a switcher would need its own
            // extra interaction once already inside the card.
            HStack(spacing: 0) {
                Menu {
                    Button("Memories") { onMemoriesTap() }
                    Button("Pinned") { onPinnedTap() }
                } label: {
                    Image(systemName: "list.bullet.clipboard")
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(Color.white.opacity(0.4))
                        .frame(width: 46, height: 46)
                }

                Menu {
                    Button("Clear chat") { onClearChat() }
                    Button("Clear memory") { onClearMemory() }
                    Button("Clear both", role: .destructive) { onClearBoth() }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 17, weight: .light))
                        .foregroundColor(Color.white.opacity(0.4))
                        .frame(width: 46, height: 46)
                }
            }
            // Reusable across the app — see View+GlassBackground.swift.
            // Real interactive Liquid Glass on iOS 26+, material
            // fallback otherwise.
            .onyxGlassBackground(in: Capsule())
        }
        .padding(.horizontal, 18)
        .padding(.top, 7)
        .padding(.bottom, 12)
        .background(Color.black.opacity(0.98))
        
        LinearGradient(
            stops: [
                .init(color: .clear,               location: 0.00),
                .init(color: .white.opacity(0.18), location: 0.12),
                .init(color: .white.opacity(0.32), location: 0.50),
                .init(color: .white.opacity(0.18), location: 0.88),
                .init(color: .clear,               location: 1.00),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(height: 1)
    }
}

/*
import SwiftUI

// MARK: - Nav Bar
struct ChatNavBar: View {
    let dismiss: DismissAction
    var onMemoriesTap: () -> Void = {}
    var onClearChat: () -> Void = {}
    var onClearMemory: () -> Void = {}
    var onClearBoth: () -> Void = {}
    @EnvironmentObject var settings: UserSettings

    var body: some View {
        HStack(spacing: 8) {
            // Back arrow
            Button { dismiss() } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.04))
                        .overlay(Circle()
                        .stroke(Color.white.opacity(0.07), lineWidth: 1))
                    
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(Color.white.opacity(0.3))
                }
                .frame(width: 42, height: 42)
            }

            // Default avatar
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.08))
                    .overlay(Circle().stroke(Color.white.opacity(0.1), lineWidth: 1))
                Image(systemName: "person.fill")
                    .font(.system(size: 18))
                    .foregroundColor(Color.white.opacity(0.25))
            }
            .frame(width: 46, height: 46)
            .padding(.leading, 6)

            // Nickname
            Text(settings.nickname)
                .font(.custom("Georgia", size: 18))
                .kerning(2)
                .foregroundColor(Color.white.opacity(0.85))
                .padding(.leading, 2)

            Spacer()

            // Memories + Clear-options, grouped in one capsule — same
            // visual pattern as WhatsApp's paired video/voice call
            // icons in its chat nav bar.
            HStack(spacing: 4) {
                Button(action: onMemoriesTap) {
                    Image(systemName: "list.bullet.clipboard")
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(Color.white.opacity(0.4))
                        .frame(width: 42, height: 42)
                }

                // Ellipsis opens a native Menu with three distinct
                // clear actions — actual confirmation for each happens
                // in ChatView after a selection is made here, this menu
                // itself is just the picker, not the confirmation.
                Menu {
                    Button("Clear chat") { onClearChat() }
                    Button("Clear memory") { onClearMemory() }
                    Button("Clear both", role: .destructive) { onClearBoth() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(Color.white.opacity(0.4))
                        .frame(width: 42, height: 42)
                }
            }
            .background(Color.white.opacity(0.04))
            .overlay(
                Capsule().stroke(Color.white.opacity(0.07), lineWidth: 1)
            )
            .clipShape(Capsule())
        }
        .padding(.horizontal, 18)
        .padding(.top, 7)
        .padding(.bottom, 12)
        .background(Color.black.opacity(0.98))
        
        LinearGradient(
            stops: [
                .init(color: .clear,               location: 0.00),
                .init(color: .white.opacity(0.18), location: 0.12),
                .init(color: .white.opacity(0.32), location: 0.50),
                .init(color: .white.opacity(0.18), location: 0.88),
                .init(color: .clear,               location: 1.00),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(height: 1)
    }
}
*/
