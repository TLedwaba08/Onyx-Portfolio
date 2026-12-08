//
//  RowDivider.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Row Divider
struct RowDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 1)
            .padding(.leading, 16)
    }
}
