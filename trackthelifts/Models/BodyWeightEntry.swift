//
//  BodyWeightEntry.swift
//  TrackTheLifts
//

import Foundation
import SwiftData

enum BodyWeightSource: String, Codable {
    case manual
    case appleHealth
}

/// Stored internally in kilograms so switching the app's lbs/kg unit never degrades body-weight precision.
/// All attributes carry defaults for CloudKit compatibility.
@Model
final class BodyWeightEntry {
    var id: UUID = UUID()
    var dayKey: String = ""
    var date: Date = Date.now
    var weightKg: Double = 0
    var note: String = ""
    var sourceRaw: String = BodyWeightSource.manual.rawValue
    /// UUID of the matching `HKQuantitySample` in Apple Health, if imported from or exported to Health.
    var healthKitSampleUUID: UUID? = nil

    // CloudKit sync properties
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var isDeleted: Bool = false
    var cloudKitRecordID: String?
    var lastSyncDate: Date?

    init(
        id: UUID = UUID(),
        date: Date,
        weightKg: Double,
        note: String = "",
        source: BodyWeightSource = .manual,
        healthKitSampleUUID: UUID? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isDeleted: Bool = false,
        cloudKitRecordID: String? = nil,
        lastSyncDate: Date? = nil
    ) {
        self.id = id
        self.date = DateKey.startOfDay(for: date)
        self.dayKey = DateKey.string(from: date)
        self.weightKg = weightKg
        self.note = note
        self.sourceRaw = source.rawValue
        self.healthKitSampleUUID = healthKitSampleUUID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
        self.cloudKitRecordID = cloudKitRecordID
        self.lastSyncDate = lastSyncDate
    }

    var source: BodyWeightSource {
        get { BodyWeightSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }
}

extension WeightUnit {
    private static let bodyWeightPoundsPerKilogram: Double = 2.2046226218

    func bodyWeightFromKilograms(_ kg: Double) -> Double {
        switch self {
        case .kilograms: return kg
        case .pounds: return kg * Self.bodyWeightPoundsPerKilogram
        }
    }

    func bodyWeightToKilograms(_ value: Double) -> Double {
        switch self {
        case .kilograms: return value
        case .pounds: return value / Self.bodyWeightPoundsPerKilogram
        }
    }

    func formatBodyWeight(_ kg: Double, includeUnit: Bool = true) -> String {
        let converted = bodyWeightFromKilograms(kg)
        let formatted = String(format: "%.1f", converted)
        return includeUnit ? "\(formatted) \(label)" : formatted
    }

    func formatBodyWeightDelta(_ deltaKg: Double) -> String {
        let converted = bodyWeightFromKilograms(deltaKg)
        let sign = converted > 0.04 ? "+" : ""
        return "\(sign)\(String(format: "%.1f", converted)) \(label)"
    }
}

struct DailyWeightPoint: Identifiable, Equatable {
    let id: String
    let date: Date
    let weightKg: Double
    let note: String
}

struct WeeklyWeightSummary: Identifiable, Equatable {
    let id: String
    let weekStart: Date
    let weekEnd: Date
    let averageKg: Double
    let minKg: Double
    let maxKg: Double
    let entryCount: Int
    let deltaFromPreviousWeekKg: Double?

    var dateRangeLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: weekStart)) – \(formatter.string(from: weekEnd))"
    }
}

struct WeightAnalyticsReport {
    let dailyPoints: [DailyWeightPoint]
    let weeklySummaries: [WeeklyWeightSummary] // Newest week first
    let currentWeekSummary: WeeklyWeightSummary?
    let previousWeekSummary: WeeklyWeightSummary?
    let rollingSevenDayAverageKg: Double?
    let latestEntry: DailyWeightPoint?

    var weeklySummariesChronological: [WeeklyWeightSummary] {
        weeklySummaries.reversed()
    }
}

enum WeightAnalytics {
    struct RawSample {
        let dayKey: String
        let date: Date
        let weightKg: Double
        let note: String
    }

    static func analyze(
        entries: [BodyWeightEntry],
        referenceDate: Date = Date(),
        calendar: Calendar = DateKey.isoWeekCalendar
    ) -> WeightAnalyticsReport {
        let samples = entries
            .filter { !$0.isDeleted && $0.weightKg > 0 }
            .map { RawSample(dayKey: $0.dayKey, date: $0.date, weightKg: $0.weightKg, note: $0.note) }
        return analyze(samples: samples, referenceDate: referenceDate, calendar: calendar)
    }

    static func analyze(
        samples: [RawSample],
        referenceDate: Date = Date(),
        calendar: Calendar = DateKey.isoWeekCalendar
    ) -> WeightAnalyticsReport {
        let groupedByDay = Dictionary(grouping: samples, by: \.dayKey)
        let dailyPoints: [DailyWeightPoint] = groupedByDay.compactMap { key, items in
            guard !items.isEmpty else { return nil }
            let avg = items.map(\.weightKg).reduce(0, +) / Double(items.count)
            let dayDate = DateKey.date(from: key, calendar: calendar)
                ?? DateKey.startOfDay(for: items[0].date, calendar: calendar)
            let note = items.last(where: { !$0.note.isEmpty })?.note ?? ""
            return DailyWeightPoint(id: key, date: dayDate, weightKg: avg, note: note)
        }
        .sorted { $0.date < $1.date }

        let groupedByWeek = Dictionary(grouping: dailyPoints) { point in
            DateKey.startOfWeek(for: point.date, calendar: calendar)
        }

        let sortedWeekStarts = groupedByWeek.keys.sorted()
        var chronologicalWeeks: [WeeklyWeightSummary] = []

        for (index, weekStart) in sortedWeekStarts.enumerated() {
            guard let points = groupedByWeek[weekStart], !points.isEmpty else { continue }
            let weights = points.map(\.weightKg)
            let average = weights.reduce(0, +) / Double(weights.count)
            let minVal = weights.min() ?? average
            let maxVal = weights.max() ?? average
            let weekEnd = DateKey.endOfWeek(for: weekStart, calendar: calendar)
            let previousAvg = index > 0 ? chronologicalWeeks[index - 1].averageKg : nil
            let delta = previousAvg.map { average - $0 }

            let summary = WeeklyWeightSummary(
                id: DateKey.string(from: weekStart, calendar: calendar),
                weekStart: weekStart,
                weekEnd: weekEnd,
                averageKg: average,
                minKg: minVal,
                maxKg: maxVal,
                entryCount: points.count,
                deltaFromPreviousWeekKg: delta
            )
            chronologicalWeeks.append(summary)
        }

        let newestFirstWeeks = Array(chronologicalWeeks.reversed())

        let currentWeekStart = DateKey.startOfWeek(for: referenceDate, calendar: calendar)
        let previousWeekStart = calendar.date(byAdding: .day, value: -7, to: currentWeekStart) ?? currentWeekStart

        let currentWeekSummary = chronologicalWeeks.first {
            DateKey.isSameDay($0.weekStart, currentWeekStart, calendar: calendar)
        }
        let previousWeekSummary = chronologicalWeeks.first {
            DateKey.isSameDay($0.weekStart, previousWeekStart, calendar: calendar)
        }

        let refEnd = DateKey.startOfDay(for: referenceDate, calendar: calendar)
        let windowStart = DateKey.addingDays(-6, to: refEnd, calendar: calendar)
        let rollingPoints = dailyPoints.filter { $0.date >= windowStart && $0.date <= refEnd }
        let rollingAverage: Double? = rollingPoints.isEmpty
            ? nil
            : rollingPoints.map(\.weightKg).reduce(0, +) / Double(rollingPoints.count)

        return WeightAnalyticsReport(
            dailyPoints: dailyPoints,
            weeklySummaries: newestFirstWeeks,
            currentWeekSummary: currentWeekSummary,
            previousWeekSummary: previousWeekSummary,
            rollingSevenDayAverageKg: rollingAverage,
            latestEntry: dailyPoints.last
        )
    }
}
