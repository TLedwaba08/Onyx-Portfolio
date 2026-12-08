//
//  LandingView.swift
//  Onyx
//
//  Created on 2026/06/19.
//

import SwiftUI

struct LandingView: View {
    @State private var taglineVisible = false
    @State private var buttonsVisible = false
    @State private var logoVisible    = false
    
    // Consent gate — unchecked by default. The auth buttons above stay
    // disabled until this is true, so checking it is the actual
    // explicit consent action (Apple guideline 5.1.2(i)), not just
    // tapping a sign-in button. Reading the full terms via the card is
    // optional and separate from this.
    @State private var hasAgreedToTerms = false
    @State private var showTermsCard = false
    
    var onSignInApple:  () -> Void = {}
    var onSignInGoogle: () -> Void = {}
    
    var body: some View {
        ZStack(alignment: .top) {
            Color.onyxBG.ignoresSafeArea()
            
            VStack(spacing: 0) {
                
                HStack {
                    Image("Logo")
                        .resizable()
                        .frame(width: 155, height: 80)
                        .opacity(logoVisible ? 1 : 0)
                    
                    Spacer()
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
                
                Spacer()
                    .frame(maxHeight: 150)
                
                VStack(spacing: 100) {
                    VStack(spacing: 42) {
                        VStack(spacing: 23) {
                            HStack {
                                VStack (alignment: .leading, spacing: 5) {
                                    Text("Hey, ")
                                    Text("Welcome")
                                }
                                .font(.system(size: 30, weight: .bold, design: .monospaced))
                                .foregroundColor(Color.white.opacity(0.45))
                                .kerning(0.5)
                                
                                Spacer()
                            }
                            
                            LinearGradient(
                                stops: [
                                    .init(color: .clear,               location: 0.00),
                                    .init(color: .white.opacity(0.18), location: 0.12),
                                    .init(color: .white.opacity(0.32), location: 0.50),
                                    .init(color: .white.opacity(0.18), location: 0.88),
                                    .init(color: .clear,               location: 1.00),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(height: 1)
                        }
                        
                        HStack {
                            TypewriterText(
                                prefix: "meet ",
                                rotatingSuffixes: ["your onyx.", "your companion.", "your friend.", "your confidant."],
                                font: .system(size: 16, weight: .regular, design: .monospaced),
                                kerning: 3,
                                color: Color.white.opacity(0.45),
                                isTargetFinished: nil,
                                startTrigger: taglineVisible,
                                showCursorWhenDone: true
                            )
                            
                            Spacer()
                        }
                        .opacity(taglineVisible ? 1 : 0)
                        .offset(y: taglineVisible ? 0 : 8)
                        .animation(.easeOut(duration: 0.6), value: taglineVisible)
                    }
                    
                    VStack(spacing: 15) {
                        GoogleAuthButton(
                            label: "Continue with Google",
                            icon: .asset("google.icon"),
                            isEnabled: hasAgreedToTerms,
                            action: onSignInGoogle
                        )
                        
                        AppleAuthButton(
                            label: "Continue with Apple",
                            icon: .system("apple.logo"),
                            isEnabled: hasAgreedToTerms,
                            action: onSignInApple
                        )
                    }
                    .opacity(buttonsVisible ? 1 : 0)
                    .offset(y: buttonsVisible ? 0 : 12)
                }
                .padding(.horizontal, 22)
                
                Spacer()
                
                // Consent row — anchored near the bottom of the screen,
                // deliberately separate from the centered heading/button
                // group above. Still the same gate (hasAgreedToTerms
                // disables both auth buttons until checked); this is
                // just where it visually sits.
                HStack(alignment: .center, spacing: 11) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            hasAgreedToTerms.toggle()
                            if hasAgreedToTerms {
                                showTermsCard = true
                            }
                        }
                    } label: {
                        Image(systemName: hasAgreedToTerms ? "checkmark.square.fill" : "square")
                            .font(.system(size: 15, weight: .light))
                            .foregroundColor(hasAgreedToTerms ? Color.white.opacity(0.7) : Color.white.opacity(0.3))
                    }
                    .padding(.top, 1)
                    
                    Text("by continuing, you agree that messages are processed by AI to generate replies.")
                        .foregroundColor(Color.white.opacity(0.35))
                    
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .kerning(0.5)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 20)
                .opacity(buttonsVisible ? 1 : 0)
            }
            
            if showTermsCard {
                TermsCard(onDismiss: { showTermsCard = false })
                    .zIndex(1000)
                    .transition(.opacity)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.5).delay(0.1))  { logoVisible    = true }
            withAnimation(.easeOut(duration: 0.5).delay(0.35)) { taglineVisible = true }
            withAnimation(.easeOut(duration: 0.5).delay(0.55)) { buttonsVisible = true }
        }
    }
}

#Preview {
    LandingView()
}

/*
import SwiftUI

// REVAMPED — removed SpaceBackground (black hole, stars, nebulae).
// That visual language leaned cosmic/dramatic, a different emotional
// register than Onyx's actual established personality (dry, unbothered,
// texting-friend energy) — the mismatch was set before the character
// voice fully solidified into what it is now. Flat background now
// matches the same visual world as the rest of the app (Color.onyxBG,
// same as ChatView/SettingsView), rather than a separate "epic intro"
// the app never revisits again after onboarding.
struct LandingView: View {
    @State private var taglineVisible = false
    @State private var buttonsVisible = false
    @State private var logoVisible    = false

    var onSignInApple:  () -> Void = {}
    var onSignInGoogle: () -> Void = {}

    var body: some View {
        ZStack(alignment: .top) {
            Color.onyxBG.ignoresSafeArea()
            
            VStack(spacing: 0) {
                
                // ── Logo — small top header, not part of the centered group ──
                HStack {
                    Image("Logo")
                        .resizable()
                        .frame(width: 155, height: 80)
                        .opacity(logoVisible ? 1 : 0)
                    
                    Spacer()
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
                
                Spacer()
                    .frame(maxHeight: 150)
                
                // ── Centered group — tagline + buttons together, as one
                // cohesive block in the middle of the screen, rather
                // than split across a top/bottom arrangement with a
                // large empty gap between. The space background used
                // to fill that gap visually; without it, the emptiness
                // read as bare rather than intentional.
                VStack(spacing: 100) {
                    VStack(spacing: 42) {
                        VStack(spacing: 23) {
                            HStack {
                                VStack (alignment: .leading, spacing: 5) {
                                    Text("Hey, ")
                                    Text("Welcome")
                                }
                                .font(.system(size: 30, weight: .bold, design: .monospaced))
                                .foregroundColor(Color.white.opacity(0.45))
                                .kerning(0.5)
                                
                                Spacer()
                            }
                            
                            LinearGradient(
                                stops: [
                                    .init(color: .clear,               location: 0.00),
                                    .init(color: .white.opacity(0.18), location: 0.12),
                                    .init(color: .white.opacity(0.32), location: 0.50),
                                    .init(color: .white.opacity(0.18), location: 0.88),
                                    .init(color: .clear,               location: 1.00),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(height: 1)
                        }
                    
                        HStack {
                            TypewriterText(
                                prefix: "meet ",
                                rotatingSuffixes: ["your onyx.", "your companion.", "your friend.", "your confidant."],
                                font: .system(size: 16, weight: .regular, design: .monospaced),
                                kerning: 3,
                                color: Color.white.opacity(0.45),
                                isTargetFinished: nil,
                                startTrigger: taglineVisible,
                                showCursorWhenDone: true
                            )
                            
                            Spacer()
                        }
                        .opacity(taglineVisible ? 1 : 0)
                        .offset(y: taglineVisible ? 0 : 8)
                        .animation(.easeOut(duration: 0.6), value: taglineVisible)
                    }
                    
                    VStack(spacing: 15) {
                        GoogleAuthButton(
                            label: "Continue with Google",
                            icon: .asset("google.icon"),
                            action: onSignInGoogle
                        )
                        
                        AppleAuthButton(
                            label: "Continue with Apple",
                            icon: .system("apple.logo"),
                            action: onSignInApple
                        )
                    }
                    .opacity(buttonsVisible ? 1 : 0)
                    .offset(y: buttonsVisible ? 0 : 12)
                }
                .padding(.horizontal, 22)
                
                Spacer()
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.5).delay(0.1))  { logoVisible    = true }
            withAnimation(.easeOut(duration: 0.5).delay(0.35)) { taglineVisible = true }
            withAnimation(.easeOut(duration: 0.5).delay(0.55)) { buttonsVisible = true }
        }
    }
}

#Preview {
    LandingView()
}
*/
