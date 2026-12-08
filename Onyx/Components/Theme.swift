//
//  Theme.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Colours
extension Color {
    static let onyxBG      = Color(hex: "#080808")
    static let onyxSurface = Color(hex: "#101010")
    static let onyxText    = Color(hex: "#e0e0e0")
    static let onyxMuted   = Color(hex: "#444444")

    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var rgb: UInt64 = 0
        Scanner(string: h).scanHexInt64(&rgb)
        self.init(
            red:   Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8)  & 0xFF) / 255,
            blue:  Double( rgb        & 0xFF) / 255
        )
    }
}
