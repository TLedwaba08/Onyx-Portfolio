//
//  AccountDetailsSection.swift
//  Onyx
//
//  Created on 2026/06/15.
//

import SwiftUI

// MARK: - Account Details Section
struct AccountDetailsSection: View {
    @Binding var displayName:   String
    let email:                  String
    @Binding var isEditingName: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Account Details")
                    .font(.system(size: 9, weight: .light, design: .monospaced))
                    .kerning(2.5)
                    .textCase(.uppercase)
                    .foregroundColor(Color.white.opacity(0.25))
                Spacer()
            }

            VStack(spacing: 0) {
                // Display name
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: "person")
                        .font(.system(size: 18, weight: .ultraLight))
                        .foregroundColor(Color.white.opacity(0.3))
                        .frame(width: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Display Name")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)

                        if isEditingName {
                            TextField("", text: $displayName)
                                .font(.system(size: 13, weight: .light, design: .monospaced))
                                .foregroundColor(Color.white.opacity(0.8))
                                .onSubmit { isEditingName = false }
                        } else {
                            Text(displayName)
                                .font(.system(size: 13, weight: .light, design: .monospaced))
                                .foregroundColor(Color.white.opacity(0.75))
                        }
                    }

                    Spacer()

                    Button { isEditingName.toggle() } label: {
                        Image(systemName: isEditingName ? "checkmark" : "pencil")
                            .font(.system(size: 15, weight: .light))
                            .foregroundColor(Color.white.opacity(0.25))
                            .frame(width: 32, height: 32)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 1)
                    .padding(.leading, 16)

                // Email — read only
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: "envelope")
                        .font(.system(size: 18, weight: .ultraLight))
                        .foregroundColor(Color.white.opacity(0.3))
                        .frame(width: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Email")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                        Text(email)
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                    }

                    Spacer()

                    Text("read only")
                        .font(.system(size: 9, weight: .light, design: .monospaced))
                        .kerning(1)
                        .foregroundColor(Color.white.opacity(0.15))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 1)
                    .padding(.leading, 16)

                // Member since
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: "calendar")
                        .font(.system(size: 18, weight: .ultraLight))
                        .foregroundColor(Color.white.opacity(0.3))
                        .frame(width: 42)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Member Since")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.onyxMuted)
                        Text("June 2026")
                            .font(.system(size: 13, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.75))
                    }

                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(Color.white.opacity(0.04))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.white.opacity(0.07), lineWidth: 1))
            .cornerRadius(16)
        }
    }
}
