//
//  StreakDetailCard.swift
//  Onyx
//
//  Created on 2026/07/04.
//

import SwiftUI

// MARK: - Streak Detail Card
/// Presented as a blurred card over the dimmed HomeView, not a full-screen
/// push — tapping the streak pill brings this up, tapping outside or the
/// close button dismisses it.
struct StreakDetailCard: View {
    let activeDays: [String]       // "yyyy-MM-dd" strings, across ALL history
    let monthlyStats: [String: MonthlyStat]   // keyed "yyyy-MM" — one entry per month
    let longestStreak: Int
    var onDismiss: () -> Void = {}

    @State private var cardVisible = false
    @State private var displayedMonth: Date = Date()

    private var monthDays: [CalendarDay] {
        buildCalendarGrid()
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: displayedMonth)
    }

    private var monthKey: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: displayedMonth)
    }

    private var monthlyStat: MonthlyStat {
        monthlyStats[monthKey] ?? .empty
    }

    private var isCurrentMonth: Bool {
        Calendar.current.isDate(displayedMonth, equalTo: Date(), toGranularity: .month)
    }

    private var daysActiveThisMonth: Int {
        monthDays.filter { $0.isActive }.count
    }

    // For the current month, "elapsed" is today's day-of-month. For a past
    // month, the whole month already happened, so it's the full day count.
    private var daysElapsedThisMonth: Int {
        let calendar = Calendar.current
        if isCurrentMonth {
            return calendar.component(.day, from: Date())
        }
        return calendar.range(of: .day, in: .month, for: displayedMonth)?.count ?? 30
    }

    private var vibeLabel: String {
        StreakService.monthVibe(
            daysActive: daysActiveThisMonth,
            daysElapsedInMonth: daysElapsedThisMonth,
            notableCount: monthlyStat.notableCount
        )
    }

    var body: some View {
        ZStack {
            // Dimmed, blurred backdrop — tapping it dismisses.
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            // Card
            VStack(spacing: 24) {
                HStack {
                    HStack(spacing: 10) {
                        monthNavButton(systemName: "chevron.left", disabled: false) {
                            changeMonth(by: -1)
                        }

                        Text(monthTitle)
                            .font(.system(size: 15, weight: .light, design: .monospaced))
                            .kerning(2)
                            .foregroundColor(Color.white.opacity(0.7))
                            .frame(minWidth: 128)
                            .multilineTextAlignment(.center)

                        monthNavButton(systemName: "chevron.right", disabled: isCurrentMonth) {
                            changeMonth(by: 1)
                        }
                    }

                    Spacer()

                    GlassIconButton(systemName: "xmark", size: 28, iconSize: 12, iconWeight: .medium, iconOpacity: 0.4) {
                        dismiss()
                    }
                }

                calendarGrid

                statsRow
            }
            .padding(22)
            .onyxGlassBackground(in: RoundedRectangle(cornerRadius: 26), interactive: false)
            .padding(.horizontal, 24)
            .scaleEffect(cardVisible ? 1 : 0.92)
            .opacity(cardVisible ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                cardVisible = true
            }
        }
    }

    // MARK: - Month navigation
    private func changeMonth(by value: Int) {
        guard let newMonth = Calendar.current.date(byAdding: .month, value: value, to: displayedMonth) else { return }
        // Never allow paging into a future month.
        if newMonth > Date() && !Calendar.current.isDate(newMonth, equalTo: Date(), toGranularity: .month) {
            return
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            displayedMonth = newMonth
        }
    }

    private func monthNavButton(systemName: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Color.white.opacity(disabled ? 0.12 : 0.4))
                .frame(width: 26, height: 26)
                .background(Color.white.opacity(disabled ? 0.02 : 0.05))
                .clipShape(Circle())
        }
        .disabled(disabled)
    }

    private func dismiss() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            cardVisible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            onDismiss()
        }
    }

    // MARK: - Calendar grid
    private var calendarGrid: some View {
        let weekdaySymbols = ["S", "M", "T", "W", "T", "F", "S"]
        let columns = Array(repeating: GridItem(.flexible()), count: 7)

        return VStack(spacing: 10) {
            HStack {
                ForEach(weekdaySymbols.indices, id: \.self) { i in
                    Text(weekdaySymbols[i])
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.25))
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(monthDays) { day in
                    dayCell(day)
                }
            }
        }
    }

    private func dayCell(_ day: CalendarDay) -> some View {
        Group {
            if let number = day.dayNumber {
                ZStack {
                    Circle()
                        .fill(day.isActive ? Color(hex: "#7CFF8A").opacity(0.18) : Color.white.opacity(0.03))
                        .overlay(
                            Circle().stroke(
                                day.isToday ? Color.white.opacity(0.35) : Color.clear,
                                lineWidth: 1
                            )
                        )

                    if day.isActive {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(hex: "#7CFF8A"))
                    } else {
                        Text("\(number)")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.25))
                    }
                }
                .frame(height: 30)
            } else {
                Color.clear.frame(height: 30)
            }
        }
    }

    private func buildCalendarGrid() -> [CalendarDay] {
        var calendar = Calendar.current
        calendar.firstWeekday = 1 // Sunday

        let referenceDate = displayedMonth
        guard
            let range = calendar.range(of: .day, in: .month, for: referenceDate),
            let firstOfMonth = calendar.date(
                from: calendar.dateComponents([.year, .month], from: referenceDate)
            )
        else { return [] }

        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingEmpty = firstWeekday - 1 // how many blank cells before day 1

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")

        let showingCurrentMonth = isCurrentMonth
        let todayDayNumber = calendar.component(.day, from: Date())

        var days: [CalendarDay] = (0..<leadingEmpty).map { _ in
            CalendarDay(dayNumber: nil, isActive: false, isToday: false)
        }

        for dayNum in range {
            var comps = calendar.dateComponents([.year, .month], from: referenceDate)
            comps.day = dayNum
            guard let date = calendar.date(from: comps) else { continue }
            let dateString = dateFormatter.string(from: date)

            days.append(
                CalendarDay(
                    dayNumber: dayNum,
                    isActive: activeDays.contains(dateString),
                    isToday: showingCurrentMonth && dayNum == todayDayNumber
                )
            )
        }

        return days
    }

    // MARK: - Stats row
    private var statsRow: some View {
        HStack(spacing: 0) {
            statItem(value: "\(daysActiveThisMonth)", label: "days active")
            Divider().overlay(Color.white.opacity(0.08)).frame(height: 32)
            statItem(value: "\(longestStreak)", label: "longest streak")
            Divider().overlay(Color.white.opacity(0.08)).frame(height: 32)
            statItem(value: vibeLabel, label: isCurrentMonth ? "this month" : "that month")
        }
    }

    private func statItem(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 15, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(label)
                .font(.system(size: 9, weight: .light, design: .monospaced))
                .kerning(0.5)
                .foregroundColor(Color.white.opacity(0.3))
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    ZStack {
        Color.onyxBG.ignoresSafeArea()
        StreakDetailCard(
            activeDays: ["2026-07-01", "2026-07-02", "2026-07-03", "2026-07-04"],
            monthlyStats: ["2026-07": MonthlyStat(messages: 142, screenTimeSeconds: 8040, notableCount: 3)],
            longestStreak: 21
        )
    }
}

/*
import SwiftUI

// MARK: - Streak Detail Card
/// Presented as a blurred card over the dimmed HomeView, not a full-screen
/// push — tapping the streak pill brings this up, tapping outside or the
/// close button dismisses it.
struct StreakDetailCard: View {
    let activeDays: [String]       // "yyyy-MM-dd" strings
    let monthlyStat: MonthlyStat
    let longestStreak: Int
    var onDismiss: () -> Void = {}

    @State private var cardVisible = false

    private var monthDays: [CalendarDay] {
        buildCalendarGrid()
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.dateFormat = "MMMM"
        return f.string(from: Date())
    }

    private var daysActiveThisMonth: Int {
        monthDays.filter { $0.isActive }.count
    }

    private var daysElapsedThisMonth: Int {
        Calendar.current.component(.day, from: Date())
    }

    private var vibeLabel: String {
        StreakService.monthVibe(
            daysActive: daysActiveThisMonth,
            daysElapsedInMonth: daysElapsedThisMonth,
            notableCount: monthlyStat.notableCount
        )
    }

    var body: some View {
        ZStack {
            // Dimmed, blurred backdrop — tapping it dismisses.
            Color.black.opacity(0.4)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            // Card
            VStack(spacing: 24) {
                HStack {
                    Text(monthTitle)
                        .font(.system(size: 15, weight: .light, design: .monospaced))
                        .kerning(2)
                        .foregroundColor(Color.white.opacity(0.7))
                    Spacer()
                    GlassIconButton(systemName: "xmark", size: 28, iconSize: 12, iconWeight: .medium, iconOpacity: 0.4) {
                        dismiss()
                    }
                }

                calendarGrid

                statsRow
            }
            .padding(22)
            .onyxGlassBackground(in: RoundedRectangle(cornerRadius: 26), interactive: false)
            .padding(.horizontal, 24)
            .scaleEffect(cardVisible ? 1 : 0.92)
            .opacity(cardVisible ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
                cardVisible = true
            }
        }
    }

    private func dismiss() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            cardVisible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            onDismiss()
        }
    }

    // MARK: - Calendar grid
    private var calendarGrid: some View {
        let weekdaySymbols = ["S", "M", "T", "W", "T", "F", "S"]
        let columns = Array(repeating: GridItem(.flexible()), count: 7)

        return VStack(spacing: 10) {
            HStack {
                ForEach(weekdaySymbols.indices, id: \.self) { i in
                    Text(weekdaySymbols[i])
                        .font(.system(size: 10, weight: .light, design: .monospaced))
                        .foregroundColor(Color.white.opacity(0.25))
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(monthDays) { day in
                    dayCell(day)
                }
            }
        }
    }

    private func dayCell(_ day: CalendarDay) -> some View {
        Group {
            if let number = day.dayNumber {
                ZStack {
                    Circle()
                        .fill(day.isActive ? Color(hex: "#7CFF8A").opacity(0.18) : Color.white.opacity(0.03))
                        .overlay(
                            Circle().stroke(
                                day.isToday ? Color.white.opacity(0.35) : Color.clear,
                                lineWidth: 1
                            )
                        )

                    if day.isActive {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Color(hex: "#7CFF8A"))
                    } else {
                        Text("\(number)")
                            .font(.system(size: 10, weight: .light, design: .monospaced))
                            .foregroundColor(Color.white.opacity(0.25))
                    }
                }
                .frame(height: 30)
            } else {
                Color.clear.frame(height: 30)
            }
        }
    }

    private func buildCalendarGrid() -> [CalendarDay] {
        var calendar = Calendar.current
        calendar.firstWeekday = 1 // Sunday

        let now = Date()
        guard
            let range = calendar.range(of: .day, in: .month, for: now),
            let firstOfMonth = calendar.date(
                from: calendar.dateComponents([.year, .month], from: now)
            )
        else { return [] }

        let firstWeekday = calendar.component(.weekday, from: firstOfMonth)
        let leadingEmpty = firstWeekday - 1 // how many blank cells before day 1

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")

        let todayDayNumber = calendar.component(.day, from: now)

        var days: [CalendarDay] = (0..<leadingEmpty).map { _ in
            CalendarDay(dayNumber: nil, isActive: false, isToday: false)
        }

        for dayNum in range {
            var comps = calendar.dateComponents([.year, .month], from: now)
            comps.day = dayNum
            guard let date = calendar.date(from: comps) else { continue }
            let dateString = dateFormatter.string(from: date)

            days.append(
                CalendarDay(
                    dayNumber: dayNum,
                    isActive: activeDays.contains(dateString),
                    isToday: dayNum == todayDayNumber
                )
            )
        }

        return days
    }

    // MARK: - Stats row
    private var statsRow: some View {
        HStack(spacing: 0) {
            statItem(value: "\(daysActiveThisMonth)", label: "days active")
            Divider().overlay(Color.white.opacity(0.08)).frame(height: 32)
            statItem(value: "\(longestStreak)", label: "longest streak")
            Divider().overlay(Color.white.opacity(0.08)).frame(height: 32)
            statItem(value: vibeLabel, label: "this month")
        }
    }

    private func statItem(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 15, weight: .light, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(label)
                .font(.system(size: 9, weight: .light, design: .monospaced))
                .kerning(0.5)
                .foregroundColor(Color.white.opacity(0.3))
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    ZStack {
        Color.onyxBG.ignoresSafeArea()
        StreakDetailCard(
            activeDays: ["2026-07-01", "2026-07-02", "2026-07-03", "2026-07-04"],
            monthlyStat: MonthlyStat(messages: 142, screenTimeSeconds: 8040, notableCount: 3),
            longestStreak: 21
        )
    }
}
*/
