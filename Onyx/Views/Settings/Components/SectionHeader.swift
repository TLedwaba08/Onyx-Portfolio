//
//  SectionHeader.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Section Header
struct SectionHeader: View {
    let title: String

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 9, weight: .light, design: .monospaced))
                .kerning(2.5)
                .textCase(.uppercase)
                .foregroundColor(Color.white.opacity(0.25))
            Spacer()
        }
    }
}
