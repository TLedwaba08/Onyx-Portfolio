//
//  HomeBottomControls.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Bottom Controls
struct HomeBottomControls: View {
    @ObservedObject var viewModel: ChatViewModel

    var body: some View {
        VStack(spacing: 14) {
            HomeInputRow(viewModel: viewModel)
        }
        .padding(.leading, 25)
        .padding(.trailing, 8)
        .background(
            LinearGradient(colors:[Color.onyxBG,Color.onyxBG.opacity(0)],
                           startPoint:.bottom,endPoint:.top).ignoresSafeArea()
        )
    }
}
