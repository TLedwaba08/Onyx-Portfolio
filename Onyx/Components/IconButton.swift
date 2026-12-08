//
//  IconButton.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Reusable icon button
// Now using the shared glass background (see View+GlassBackground.swift)
// — since this component is already used throughout the app, this one
// change automatically applies the glass treatment everywhere without
// touching individual call sites. Purely visual, as before — no action
// of its own; callers wrap this in a Button or NavigationLink for the
// actual tap behavior, which is why interactive is left off here (the
// wrapping Button already provides real interactivity; this component
// itself has no gesture to respond to).
struct IconButton: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .light))
            .foregroundColor(Color.white.opacity(0.3))
            .frame(width: 44, height: 44)
            .onyxGlassBackground(in: Circle())
    }
}

/*
import SwiftUI

// MARK: - Reusable icon button
struct IconButton: View {
    let systemName: String

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.04))
                .overlay(Circle()
                .stroke(Color.white.opacity(0.07), lineWidth: 1))
            
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .light))
                .foregroundColor(Color.white.opacity(0.3))
        }
        .frame(width: 44, height: 44)
    }
}
*/
