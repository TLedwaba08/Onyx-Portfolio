//
//  HomeTopBar.swift
//  Onyx
//
//  Created on 2026/06/14.
//

import SwiftUI

// MARK: - Top Bar
struct HomeTopBar: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    var onStreakTap: () -> Void = {}

    var body: some View {
        HStack(alignment: .center) {
            Image("Logo")
                .resizable()
                .frame(width: 125, height: 65)

            Spacer()

            HStack(alignment: .center, spacing: 10) {
                StreakPill(
                    streakCounter:    authViewModel.streakCount,
                    isCheckedInToday: authViewModel.isCheckedInToday,
                    onTap: onStreakTap
                )

                NavigationLink(destination: SettingsView()) {
                    IconButton(systemName: "gearshape")
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 7)
    }
}
