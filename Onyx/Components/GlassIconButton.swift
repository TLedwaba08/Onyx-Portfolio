//
//  GlassIconButton.swift
//  Onyx
//
//  Created on 2026/09/12.
//

//  Reusable single-icon button with the glass treatment already built
//  in — the pattern used for the back arrow, close buttons, and any
//  other single-icon circular button across the app. Reach for this
//  instead of hand-assembling Button + Image + onyxGlassBackground at
//  every call site.

import SwiftUI

struct GlassIconButton: View {
    let systemName: String
    var size: CGFloat = 42
    var iconSize: CGFloat = 18
    var iconWeight: Font.Weight = .light
    var iconOpacity: Double = 0.3
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: iconWeight))
                .foregroundColor(Color.white.opacity(iconOpacity))
                .frame(width: size, height: size)
                .onyxGlassBackground(in: Circle())
        }
    }
}
