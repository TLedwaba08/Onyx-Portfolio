//
//  PinnedMessagesCard.swift
//  Onyx
//
//  Created on 2026/09/12.
//

//  Matches MemoriesCard's established overlay pattern exactly —
//  reusing an existing, proven visual language rather than inventing
//  a new one, and avoiding a full navigation destination that would
//  add to the app's screen count. Pinned messages read directly from
//  ChatViewModel's already-loaded messages array, since pin state
//  lives on the same messages rather than needing a separate fetch.

import SwiftUI

struct PinnedMessagesCard: View {
    @ObservedObject var viewModel: ChatViewModel
    var onDismiss: () -> Void = {}

    @State private var cardVisible = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 20) {
                HStack {
                    Text("pinned")
                        .font(.system(size: 15, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.7))
                    Spacer()
                    GlassIconButton(systemName: "xmark", size: 28, iconSize: 12, iconWeight: .medium, iconOpacity: 0.4) {
                        dismiss()
                    }
                }

                if viewModel.pinnedMessages.isEmpty {
                    emptyState
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            ForEach(viewModel.pinnedMessages) { message in
                                pinnedRow(message)
                            }
                        }
                    }
                    .frame(maxHeight: 420)
                }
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

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("nothing pinned yet")
                .font(.system(size: 13, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.4))
            Text("hold a message to keep it here, up to 5")
                .font(.system(size: 11, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.25))
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 20)
    }

    private func pinnedRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(message.text)
                    .font(.system(size: 12, weight: .light, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
                Text(message.isUser ? "you" : "onyx")
                    .font(.system(size: 9, weight: .light, design: .monospaced))
                    .kerning(1)
                    .foregroundColor(Color.white.opacity(0.3))
            }

            Spacer()

            Button {
                viewModel.togglePin(message)
            } label: {
                Image(systemName: "pin.slash")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color.white.opacity(0.3))
                    .frame(width: 24, height: 24)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.03))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.06), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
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


/*
import SwiftUI

struct PinnedMessagesCard: View {
    @ObservedObject var viewModel: ChatViewModel
    var onDismiss: () -> Void = {}

    @State private var cardVisible = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 20) {
                HStack {
                    Text("pinned")
                        .font(.system(size: 15, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.7))
                    Spacer()
                    Button(action: dismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.4))
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.06))
                            .clipShape(Circle())
                    }
                }

                if viewModel.pinnedMessages.isEmpty {
                    emptyState
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            ForEach(viewModel.pinnedMessages) { message in
                                pinnedRow(message)
                            }
                        }
                    }
                    .frame(maxHeight: 420)
                }
            }
            .padding(22)
            .background(Color(hex: "#141414"))
            .overlay(
                RoundedRectangle(cornerRadius: 26)
                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 26))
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

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("nothing pinned yet")
                .font(.system(size: 13, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.4))
            Text("hold a message to keep it here, up to 5")
                .font(.system(size: 11, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.25))
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 20)
    }

    private func pinnedRow(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(message.text)
                    .font(.system(size: 12, weight: .light, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
                Text(message.isUser ? "you" : "onyx")
                    .font(.system(size: 9, weight: .light, design: .monospaced))
                    .kerning(1)
                    .foregroundColor(Color.white.opacity(0.3))
            }

            Spacer()

            Button {
                viewModel.togglePin(message)
            } label: {
                Image(systemName: "pin.slash")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color.white.opacity(0.3))
                    .frame(width: 24, height: 24)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.03))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.06), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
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
*/
