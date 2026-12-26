import XCTest
@testable import trackthelifts

final class DailyTrackersTests: XCTestCase {
    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        return cal
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 8) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: - DateKey & StreakCalculator

    func testDateKeyRoundTrip() {
        let date = makeDate(2026, 9, 15)
        let key = DateKey.string(from: date, calendar: utcCalendar)
        XCTAssertEqual(key, "2026-09-15")
        let parsed = DateKey.date(from: key, calendar: utcCalendar)
        XCTAssertNotNil(parsed)
        XCTAssertTrue(DateKey.isSameDay(date, parsed!, calendar: utcCalendar))
    }

    func testStreakStaysAliveWhenYesterdayCompleted() {
        let ref = makeDate(2026, 9, 15)
        let keys: Set<String> = ["2026-09-14", "2026-09-13", "2026-09-12"]
        XCTAssertEqual(StreakCalculator.currentStreak(completedDayKeys: keys, referenceDate: ref, calendar: utcCalendar), 3)
    }

    func testStreakBreaksWhenBothTodayAndYesterdayMissed() {
        let ref = makeDate(2026, 9, 15)
        let keys: Set<String> = ["2026-09-13", "2026-09-12"]
        XCTAssertEqual(StreakCalculator.currentStreak(completedDayKeys: keys, referenceDate: ref, calendar: utcCalendar), 0)
    }

    func testAdherenceRateCountsHitsInWindow() {
        let ref = makeDate(2026, 9, 15)
        let keys: Set<String> = ["2026-09-15", "2026-09-14", "2026-09-12", "2026-09-01"]
        let rate = StreakCalculator.adherenceRate(completedDayKeys: keys, days: 7, endingOn: ref, calendar: utcCalendar)
        XCTAssertEqual(rate, 3.0 / 7.0, accuracy: 0.0001)
    }

    // MARK: - WeightAnalytics

    func testWeightAnalyticsComputesWeeklyAveragesAndDelta() {
        // Week 1 (Mon Sep 7 – Sun Sep 13, 2026): 80.0, 81.0 -> avg 80.5
        // Week 2 (Mon Sep 14 – Sun Sep 20, 2026): 79.0, 80.0 -> avg 79.5, delta -1.0
        let samples: [WeightAnalytics.RawSample] = [
            .init(dayKey: "2026-09-07", date: makeDate(2026, 9, 7), weightKg: 80.0, note: ""),
            .init(dayKey: "2026-09-10", date: makeDate(2026, 9, 10), weightKg: 81.0, note: ""),
            .init(dayKey: "2026-09-14", date: makeDate(2026, 9, 14), weightKg: 79.0, note: ""),
            .init(dayKey: "2026-09-15", date: makeDate(2026, 9, 15), weightKg: 80.0, note: "fasted"),
        ]

        let report = WeightAnalytics.analyze(
            samples: samples,
            referenceDate: makeDate(2026, 9, 15),
            calendar: utcCalendar
        )

        XCTAssertEqual(report.weeklySummaries.count, 2)
        XCTAssertEqual(report.currentWeekSummary?.averageKg ?? 0, 79.5, accuracy: 0.001)
        XCTAssertEqual(report.previousWeekSummary?.averageKg ?? 0, 80.5, accuracy: 0.001)
        XCTAssertEqual(report.currentWeekSummary?.deltaFromPreviousWeekKg ?? 0, -1.0, accuracy: 0.001)
        XCTAssertEqual(report.latestEntry?.weightKg ?? 0, 80.0, accuracy: 0.001)
        XCTAssertEqual(report.rollingSevenDayAverageKg ?? 0, (81.0 + 79.0 + 80.0) / 3.0, accuracy: 0.001)
    }

    func testBodyWeightUnitConversionRoundTrips() {
        let kg = 80.0
        let lbs = WeightUnit.pounds.bodyWeightFromKilograms(kg)
        XCTAssertEqual(lbs, 176.37, accuracy: 0.05)
        XCTAssertEqual(WeightUnit.pounds.bodyWeightToKilograms(lbs), kg, accuracy: 0.001)
        XCTAssertEqual(WeightUnit.kilograms.formatBodyWeightDelta(0.5), "+0.5 kg")
        XCTAssertEqual(WeightUnit.kilograms.formatBodyWeightDelta(-0.4), "-0.4 kg")
    }

    // MARK: - WaterUnit

    func testWaterUnitConversionsAndFormatting() {
        XCTAssertEqual(WaterUnit.ml.format(500), "500 ml")
        XCTAssertEqual(WaterUnit.ml.format(1500, compact: true), "1.50 L")
        let ozML = WaterUnit.oz.toML(16)
        XCTAssertEqual(WaterUnit.oz.fromML(ozML), 16, accuracy: 0.001)
        XCTAssertEqual(WaterUnit.oz.format(ozML), "16 oz")
        XCTAssertEqual(WaterUnit.ml.quickPresets.count, 3)
        XCTAssertEqual(WaterUnit.oz.quickPresets.count, 3)
    }

    // MARK: - SupplementPreset

    func testRemainingSupplementPresetsExcludesAddedCaseInsensitively() {
        let allCount = SupplementPreset.curated.count
        XCTAssertEqual(SupplementPreset.remaining(excluding: []).count, allCount)

        let afterTwo = SupplementPreset.remaining(excluding: ["  creatine ", "VITAMIN D3"])
        XCTAssertEqual(afterTwo.count, allCount - 2)
        XCTAssertFalse(afterTwo.contains { $0.name == "Creatine" })
        XCTAssertFalse(afterTwo.contains { $0.name == "Vitamin D3" })

        let afterAll = SupplementPreset.remaining(excluding: SupplementPreset.curated.map(\.name))
        XCTAssertTrue(afterAll.isEmpty)
    }

    // MARK: - HealthKitWeightSyncPolicy

    func testHealthKitWeightSyncRequiresEnabledAvailableAndPro() {
        XCTAssertTrue(HealthKitWeightSyncPolicy.shouldSync(isEnabled: true, isHealthDataAvailable: true, hasProAccess: true))
        XCTAssertFalse(HealthKitWeightSyncPolicy.shouldSync(isEnabled: false, isHealthDataAvailable: true, hasProAccess: true))
        XCTAssertFalse(HealthKitWeightSyncPolicy.shouldSync(isEnabled: true, isHealthDataAvailable: false, hasProAccess: true))
        XCTAssertFalse(HealthKitWeightSyncPolicy.shouldSync(isEnabled: true, isHealthDataAvailable: true, hasProAccess: false))
    }

    func testHealthKitWeightReconcileDedupesAndProtectsManualEntries() {
        let existingHealthUUID = UUID()
        let manualEntryID = UUID()
        let existingHealthEntryID = UUID()
        let newerSameDaySampleUUID = UUID()
        let freshDaySampleUUID = UUID()

        let existing: [HealthKitWeightSyncPolicy.ExistingRecord] = [
            // Already imported sample on Sep 12
            .init(id: UUID(), dayKey: "2026-09-12", source: .appleHealth, healthKitSampleUUID: existingHealthUUID, weightKg: 80.0),
            // Manual entry on Sep 13 — must NOT be overwritten by Apple Health
            .init(id: manualEntryID, dayKey: "2026-09-13", source: .manual, healthKitSampleUUID: nil, weightKg: 79.8),
            // Apple Health entry on Sep 14 — SHOULD update when a newer Health sample arrives
            .init(id: existingHealthEntryID, dayKey: "2026-09-14", source: .appleHealth, healthKitSampleUUID: UUID(), weightKg: 80.2),
        ]

        let samples: [HealthKitBodyWeightSample] = [
            // Duplicate of already imported UUID
            .init(uuid: existingHealthUUID, date: makeDate(2026, 9, 12, hour: 7), weightKg: 80.0),
            // Same day as manual entry
            .init(uuid: UUID(), date: makeDate(2026, 9, 13, hour: 8), weightKg: 81.5),
            // Newer sample on Sep 14 (two readings, should pick 9 AM = 79.6)
            .init(uuid: UUID(), date: makeDate(2026, 9, 14, hour: 7), weightKg: 80.1),
            .init(uuid: newerSameDaySampleUUID, date: makeDate(2026, 9, 14, hour: 9), weightKg: 79.6),
            // Brand new day Sep 15
            .init(uuid: freshDaySampleUUID, date: makeDate(2026, 9, 15, hour: 7), weightKg: 79.4),
        ]

        let actions = HealthKitWeightSyncPolicy.reconcile(
            samples: samples,
            existing: existing,
            calendar: utcCalendar
        )

        XCTAssertEqual(actions.count, 2)
        XCTAssertEqual(
            actions[0],
            .updateExistingHealthSample(
                entryID: existingHealthEntryID,
                sample: HealthKitBodyWeightSample(
                    uuid: newerSameDaySampleUUID,
                    date: makeDate(2026, 9, 14, hour: 9),
                    weightKg: 79.6
                )
            )
        )
        XCTAssertEqual(
            actions[1],
            .insert(
                dayKey: "2026-09-15",
                sample: HealthKitBodyWeightSample(
                    uuid: freshDaySampleUUID,
                    date: makeDate(2026, 9, 15, hour: 7),
                    weightKg: 79.4
                )
            )
        )
    }
}
