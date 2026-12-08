//
//  SettingsNavBar.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Nav Bar
struct SettingsNavBar: View {
    let dismiss: DismissAction
    let title: String

    var body: some View {
        HStack {
            GlassIconButton(systemName: "chevron.left", size: 40) {
                dismiss()
            }

            Spacer()

            Text(title)
                .font(.custom("Georgia", size: 18))
                .kerning(3)
                .textCase(.uppercase)
                .foregroundColor(Color.white.opacity(0.6))

            Spacer()

            // Balance the back button
            Color.clear.frame(width: 32, height: 32)
        }
        .padding(.horizontal, 18)
        .padding(.top, 7)
        .padding(.bottom, 14)
        .background {
            // Tint removed entirely — prioritizing genuine transparency
            // over correcting the material's native grey tone, per
            // feedback. .ignoresSafeArea(edges: .top) makes the blur
            // extend all the way to the true top of the screen,
            // including under the status bar/notch — without this, the
            // material only covered its own safe-area-respecting
            // frame, leaving a visible gap of plain background color
            // above it instead of continuous blur.
            Color.onyxBG
                .ignoresSafeArea(edges: .top)
        }
    }
}

/*
import SwiftUI

// MARK: - Nav Bar
struct SettingsNavBar: View {
    let dismiss: DismissAction
    let title: String

    var body: some View {
        HStack {
            Button { dismiss() } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.04))
                        .overlay(Circle()
                        .stroke(Color.white.opacity(0.07), lineWidth: 1))
                    
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .light))
                        .foregroundColor(Color.white.opacity(0.3))
                    //  .font(.system(size: 11, weight: .light))
                }
                .frame(width: 34, height: 34)
            }

            Spacer()

            Text(title)
                .font(.custom("Georgia", size: 18))
                .kerning(3)
                .textCase(.uppercase)
                .foregroundColor(Color.white.opacity(0.6))

            Spacer()

            // Balance the back button
            Color.clear.frame(width: 32, height: 32)
        }
        .padding(.horizontal, 18)
        .padding(.top, 7)
    //    .padding(.top, 56)
        .padding(.bottom, 14)
        .background(Color.onyxBG)
        /*
        .overlay(
            Rectangle()
                .fill(Color.white.opacity(0.06))
                .frame(height: 1),
            alignment: .bottom
        )
        */
        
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
