//
//  SwipeBackEnabled.swift
//  Onyx
//
//  Created on 2026/07/03.
//

import SwiftUI

// MARK: - Swipe Back Enabled
/// Re-enables the interactive edge-swipe-to-go-back gesture on views
/// that hide the system navigation bar. Hiding the nav bar via
/// .navigationBarHidden(true) can silently disable the swipe gesture
/// too, since they're tied together by default in NavigationStack —
/// this restores it by reaching into the underlying UINavigationController.
struct SwipeBackEnabled: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(SwipeBackEnablerRepresentable())
    }
}

private struct SwipeBackEnablerRepresentable: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        SwipeBackEnablerController()
    }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

private final class SwipeBackEnablerController: UIViewController {
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Re-enable the gesture and make sure our own view isn't
        // blocking it from being recognized.
        navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        navigationController?.interactivePopGestureRecognizer?.delegate  = nil
    }
}

extension View {
    /// Apply to any pushed view that uses .navigationBarHidden(true)
    /// so swipe-from-edge to go back still works.
    func swipeBackEnabled() -> some View {
        modifier(SwipeBackEnabled())
    }
}
