//
//  GlassBackground.swift
//  Onyx
//
//  Created on 2026/09/12.
//

//    One reusable call site for the "glass button" treatment, rather
//  than repeating the same #available branch at every button that
//  wants it. On iOS 26+, uses Apple's real native Liquid Glass
//  material (genuine specularity/refraction, not just a blur). On
//  older versions, falls back to .ultraThinMaterial with a subtle
//  border — visually close, though not the real thing — so the app
//  still supports pre-iOS 26 devices without excluding anyone just
//  for this one cosmetic detail.
//
//  interactive: true (the default) makes the glass genuinely respond
//  to touch and drag — a real reflective highlight that shifts with
//  the gesture, using Apple's own .interactive() glass variant. This
//  only has real effect on iOS 26+; the older-OS fallback has no
//  equivalent, since .ultraThinMaterial has no touch-reactive behavior
//  at all.
 
import SwiftUI
 
extension View {
    @ViewBuilder
    func onyxGlassBackground<S: Shape>(in shape: S, interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            let glass: Glass = interactive ? .regular.interactive() : .regular
            self.glassEffect(glass, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.15), lineWidth: 1))
        }
    }
}
