//
//  DangerSection.swift
//  Onyx
//
//  Created on 2026/06/15.
//

import SwiftUI

// MARK: - Danger Section
struct DangerSection: View {
    @Binding var showConfirm: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Account Deletion")
                    .font(.system(size: 9, weight: .light, design: .monospaced))
                    .kerning(2.5)
                    .textCase(.uppercase)
                    .foregroundColor(Color.white.opacity(0.25))
                Spacer()
            }

            Button { showConfirm = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "trash")
                        .font(.system(size: 18, weight: .ultraLight))
                        .foregroundColor(Color.red.opacity(0.55))
                        .frame(width: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Delete Account")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.red.opacity(0.6))
                        Text("Removes your sign-in account and profile")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.red.opacity(0.3))
                    }

                    Spacer()

                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .light))
                        .foregroundColor(Color.red.opacity(0.2))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(Color.red.opacity(0.04))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.red.opacity(0.12), lineWidth: 1))
            .cornerRadius(16)
        }
    }
}
