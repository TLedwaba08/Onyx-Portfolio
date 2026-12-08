//
//  CalendarDay.swift
//  Onyx
//
//  Created on 2026/09/12.
//

import Foundation

// MARK: - Calendar day model
struct CalendarDay: Identifiable {
    let id = UUID()
    let dayNumber: Int?   // nil = empty leading/trailing grid cell
    let isActive: Bool
    let isToday: Bool
}
