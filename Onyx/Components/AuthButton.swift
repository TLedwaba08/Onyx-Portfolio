//
//  AuthButton.swift
//  Onyx
//
//  Created on 2026/06/21.
//

import SwiftUI

// MARK: - Shared auth button
struct AuthButton: View {
    let label: String
    var icon: AuthButtonIcon? = nil
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon {
                    switch icon {
                    case .system(let name):
                        Image(systemName: name)
                            .font(.system(size: 14, weight: .light))
                            .foregroundColor(Color.white.opacity(0.7))
                    case .asset(let name):
                        Image(name)
                            .resizable()
                            .frame(width: 16, height: 16)
                    }
                }
                Text(label)
                    .font(.system(size: 16, weight: .regular, design: .default))
                    .kerning(2.5)
                    .foregroundColor(Color.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 55)
            .background(Color.white.opacity(0.05))
            .clipShape(Capsule())
        }
    }
}

// MARK: - Apple auth button
struct AppleAuthButton: View {
    let label: String
    var icon: AuthButtonIcon? = nil
    // Gates the button on the consent checkbox — dimmed and
    // non-interactive until the user has actually checked it, rather
    // than relying on the tap itself to imply consent.
    var isEnabled: Bool = true
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 8) {
                if let icon {
                    switch icon {
                    case .system(let name):
                        Image(systemName: name)
                            .font(.system(size: 18, weight: .regular))
                            .foregroundColor(.black)
                        
                    case .asset(let name):
                        Image(name)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 40, height: 40)
                    }
                }
                
                Text(label)
                    .font(.system(size: 18, weight: .regular, design: .default))
                    .foregroundColor(.black)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 57)
            .background(Color.white)
            .clipShape(
                Capsule()
            )
  
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

// MARK: - Google auth button
struct GoogleAuthButton: View {
    let label: String
    var icon: AuthButtonIcon? = nil
    var isEnabled: Bool = true
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon {
                    switch icon {
                    case .system(let name):
                        Image(systemName: name)
                            .font(.system(size: 14, weight: .light))
                            .foregroundColor(.white)
                        
                    case .asset(let name):
                        Image(name)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 16, height: 16)
                    }
                }
                
                Text(label)
                    .font(.system(size: 18, weight: .regular, design: .default))
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 57)
            .background(Color(red: 0.075, green: 0.075, blue: 0.078))
            .clipShape(Capsule())
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

/*
import SwiftUI

// MARK: - Shared auth button
struct AuthButton: View {
    let label: String
    var icon: AuthButtonIcon? = nil
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon {
                    switch icon {
                    case .system(let name):
                        Image(systemName: name)
                            .font(.system(size: 14, weight: .light))
                            .foregroundColor(Color.white.opacity(0.7))
                    case .asset(let name):
                        Image(name)
                            .resizable()
                            .frame(width: 16, height: 16)
                    }
                }
                Text(label)
                    .font(.system(size: 16, weight: .regular, design: .default))
                    .kerning(2.5)
                    .foregroundColor(Color.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 55)
            .background(Color.white.opacity(0.05))
            .clipShape(Capsule())
        }
    }
}

// MARK: - Apple auth button
struct AppleAuthButton: View {
    let label: String
    var icon: AuthButtonIcon? = nil
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 8) {
                if let icon {
                    switch icon {
                    case .system(let name):
                        Image(systemName: name)
                            .font(.system(size: 18, weight: .regular))
                            .foregroundColor(.black)
                        
                    case .asset(let name):
                        Image(name)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 40, height: 40)
                    }
                }
                
                Text(label)
                    .font(.system(size: 18, weight: .regular, design: .default))
                    .foregroundColor(.black)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 57)
            .background(Color.white)
            .clipShape(
                Capsule()
            )
  
        }
    }
}

// MARK: - Google auth button
struct GoogleAuthButton: View {
    let label: String
    var icon: AuthButtonIcon? = nil
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon {
                    switch icon {
                    case .system(let name):
                        Image(systemName: name)
                            .font(.system(size: 14, weight: .light))
                            .foregroundColor(.white)
                        
                    case .asset(let name):
                        Image(name)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 16, height: 16)
                    }
                }
                
                Text(label)
                    .font(.system(size: 18, weight: .regular, design: .default))
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 57)
            .background(Color(red: 0.075, green: 0.075, blue: 0.078))
            .clipShape(Capsule())
        }
    }
}
*/
