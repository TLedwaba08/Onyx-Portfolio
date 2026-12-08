//
//  OnyxVolumeLines.swift
//  Onyx
//
//  Created on 2026/09/11.
//

//  Shown when Onyx is about to speak but the device's output volume is
//  literally zero — actually playing audio in that case would be
//  pointless, and can read as the app being broken rather than just
//  muted. A light, in-character nudge instead of a generic system
//  message, surfaced as visible text via the existing banner mechanism
//  so it works regardless of volume, unlike audio would.

import Foundation

enum OnyxVolumeLines {
    static let lines = [
        "can you even hear me?",
        "am i speaking to myself right now?",
        "your volume's at zero btw, just saying",
        "talking into the void again, cool cool cool",
    ]

    static func random() -> String {
        lines.randomElement() ?? lines[0]
    }
}
