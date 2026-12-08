//
//  TopBanner.swift
//  Onyx
//
//  Created on 2026/06/17.
//

import SwiftUI

struct TopBanner: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(Color.white.opacity(0.5))
                .frame(width: 5, height: 5)

            Text(text)
                .font(.system(size: 12.5, weight: .regular, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.85))
                .kerning(0.2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            Capsule()
                .fill(Color(hex: "#161616"))
        )
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.4), radius: 16, x: 0, y: 6)
    }
}


#Preview {
    TopBanner(text: "hello onyx isnt currently avalia....")
}
