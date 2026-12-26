//
//  DateKey.swift
//  TrackTheLifts
//

import Foundation

enum DateKey {
    static func startOfDay(for date: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date)
    }

    static func string(from date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let day = components.day ?? 1
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        return calendar.date(from: components)
    }

    static func addingDays(_ days: Int, to date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: days, to: startOfDay(for: date, calendar: calendar)) ?? date
    }

    static func startOfWeek(for date: Date, calendar: Calendar = isoWeekCalendar) -> Date {
        let dayStart = calendar.startOfDay(for: date)
        let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: dayStart)
        return calendar.date(from: components) ?? dayStart
    }

    static func endOfWeek(for date: Date, calendar: Calendar = isoWeekCalendar) -> Date {
        let start = startOfWeek(for: date, calendar: calendar)
        return calendar.date(byAdding: .day, value: 6, to: start) ?? start
    }

    /// Monday-first calendar for consistent Monday–Sunday weekly weight averages.
    static var isoWeekCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2 // Monday
        calendar.minimumDaysInFirstWeek = 4
        calendar.timeZone = TimeZone.current
        return calendar
    }

    static func lastNDays(_ count: Int, endingOn referenceDate: Date = Date(), calendar: Calendar = .current) -> [Date] {
        let end = startOfDay(for: referenceDate, calendar: calendar)
        return (0..<count).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: end)
        }
    }

    static func isSameDay(_ lhs: Date, _ rhs: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(lhs, inSameDayAs: rhs)
    }
}

enum StreakCalculator {
    /// Computes the current streak of consecutive completed days up to `referenceDate`.
    /// If `referenceDate` itself isn't completed yet, the streak stays alive if yesterday was completed.
    static func currentStreak(
        completedDayKeys: Set<String>,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Int {
        guard !completedDayKeys.isEmpty else { return 0 }

        var cursor = DateKey.startOfDay(for: referenceDate, calendar: calendar)
        let todayKey = DateKey.string(from: cursor, calendar: calendar)

        if !completedDayKeys.contains(todayKey) {
            cursor = DateKey.addingDays(-1, to: cursor, calendar: calendar)
            let yesterdayKey = DateKey.string(from: cursor, calendar: calendar)
            if !completedDayKeys.contains(yesterdayKey) {
                return 0
            }
        }

        var streak = 0
        while completedDayKeys.contains(DateKey.string(from: cursor, calendar: calendar)) {
            streak += 1
            cursor = DateKey.addingDays(-1, to: cursor, calendar: calendar)
        }
        return streak
    }

    static func adherenceRate(
        completedDayKeys: Set<String>,
        days: Int,
        endingOn referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Double {
        guard days > 0 else { return 0 }
        let window = DateKey.lastNDays(days, endingOn: referenceDate, calendar: calendar)
        let hits = window.filter { completedDayKeys.contains(DateKey.string(from: $0, calendar: calendar)) }.count
        return Double(hits) / Double(days)
    }
}
