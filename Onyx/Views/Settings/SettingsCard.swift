//
//  SettingsCard.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Settings Card Container
struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(Color.white.opacity(0.04))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.07), lineWidth: 1)
        )
        .cornerRadius(16)
    }
}
