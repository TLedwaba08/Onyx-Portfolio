//
//  MemoriesCard.swift
//  Onyx
//
//  Created on 2026/07/30.
//

//
//  Now wired to real Firestore data via MemoriesService and the
//  separate Memory model, replacing the earlier mock MemoryItem array
//  used during UI iteration.

import SwiftUI
import FirebaseAuth

// MARK: - Memories Card
struct MemoriesCard: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    var onDismiss: () -> Void = {}

    private let service = MemoriesService()

    @State private var memories: [Memory] = []
    @State private var isLoading = true
    @State private var cardVisible = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 20) {
                HStack {
                    Text("memories")
                        .font(.system(size: 15, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.7))
                    Spacer()
                    GlassIconButton(systemName: "xmark", size: 28, iconSize: 12, iconWeight: .medium, iconOpacity: 0.4) {
                        dismiss()
                    }
                }

                if isLoading {
                    ProgressView()
                        .tint(Color.white.opacity(0.3))
                        .padding(.vertical, 30)
                } else if memories.isEmpty {
                    emptyState
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            ForEach(memories) { memory in
                                memoryRow(memory)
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
            Task { await loadMemories() }
        }
    }

    private func loadMemories() async {
        guard let uid = authViewModel.userSession?.uid else {
            isLoading = false
            return
        }
        memories = await service.fetchActiveMemories(uid: uid)
        isLoading = false
    }

    // MARK: - Empty state
    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("nothing yet")
                .font(.system(size: 13, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.4))
            Text("talk to me a bit more and i'll start noticing things")
                .font(.system(size: 11, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.25))
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 20)
    }

    // MARK: - Memory row
    private func memoryRow(_ memory: Memory) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(memory.content)
                .font(.system(size: 12, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Menu {
                // Only offered for situational memories — a stable one
                // is already protected, so showing this would just be
                // a redundant, confusing option with nothing to do.
                if memory.durability == "situational" {
                    Button("keep this always") {
                        markPermanent(memory)
                    }
                }
                Button("that's not it anymore") {
                    resolveMemory(memory)
                }
                Button("forget this", role: .destructive) {
                    forgetMemory(memory)
                }
            } label: {
                Image(systemName: "ellipsis")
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

    // MARK: - Actions
    private func markPermanent(_ memory: Memory) {
        guard let uid = authViewModel.userSession?.uid, let id = memory.id else { return }
        // Updates local state immediately so the menu option correctly
        // disappears right away, matching the same responsive-feel
        // pattern already used by resolve/forget below.
        if let index = memories.firstIndex(where: { $0.id == memory.id }) {
            memories[index].durability = "stable"
        }
        Task { await service.markPermanent(memoryId: id, uid: uid) }
    }

    private func resolveMemory(_ memory: Memory) {
        guard let uid = authViewModel.userSession?.uid, let id = memory.id else { return }
        memories.removeAll { $0.id == memory.id }
        Task { await service.markResolved(memoryId: id, uid: uid) }
    }

    private func forgetMemory(_ memory: Memory) {
        guard let uid = authViewModel.userSession?.uid, let id = memory.id else { return }
        memories.removeAll { $0.id == memory.id }
        Task { await service.forget(memoryId: id, uid: uid) }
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

#Preview {
    ZStack {
        Color.onyxBG.ignoresSafeArea()
        MemoriesCard()
            .environmentObject(AuthViewModel())
    }
}

/*
import SwiftUI
import FirebaseAuth

// MARK: - Memories Card
struct MemoriesCard: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    var onDismiss: () -> Void = {}

    private let service = MemoriesService()

    @State private var memories: [Memory] = []
    @State private var isLoading = true
    @State private var cardVisible = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 20) {
                HStack {
                    Text("memories")
                        .font(.system(size: 15, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.7))
                    Spacer()
                    GlassIconButton(systemName: "xmark", size: 28, iconSize: 12, iconWeight: .medium, iconOpacity: 0.4) {
                        dismiss()
                    }
                }

                if isLoading {
                    ProgressView()
                        .tint(Color.white.opacity(0.3))
                        .padding(.vertical, 30)
                } else if memories.isEmpty {
                    emptyState
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 12) {
                            ForEach(memories) { memory in
                                memoryRow(memory)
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
            Task { await loadMemories() }
        }
    }

    private func loadMemories() async {
        guard let uid = authViewModel.userSession?.uid else {
            isLoading = false
            return
        }
        memories = await service.fetchActiveMemories(uid: uid)
        isLoading = false
    }

    // MARK: - Empty state
    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("nothing yet")
                .font(.system(size: 13, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.4))
            Text("talk to me a bit more and i'll start noticing things")
                .font(.system(size: 11, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.25))
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 20)
    }

    // MARK: - Memory row
    private func memoryRow(_ memory: Memory) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(memory.content)
                .font(.system(size: 12, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Menu {
                Button("that's not it anymore") {
                    resolveMemory(memory)
                }
                Button("forget this", role: .destructive) {
                    forgetMemory(memory)
                }
            } label: {
                Image(systemName: "ellipsis")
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

    // MARK: - Actions
    private func resolveMemory(_ memory: Memory) {
        guard let uid = authViewModel.userSession?.uid, let id = memory.id else { return }
        memories.removeAll { $0.id == memory.id }
        Task { await service.markResolved(memoryId: id, uid: uid) }
    }

    private func forgetMemory(_ memory: Memory) {
        guard let uid = authViewModel.userSession?.uid, let id = memory.id else { return }
        memories.removeAll { $0.id == memory.id }
        Task { await service.forget(memoryId: id, uid: uid) }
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

#Preview {
    ZStack {
        Color.onyxBG.ignoresSafeArea()
        MemoriesCard()
            .environmentObject(AuthViewModel())
    }
}
*/
