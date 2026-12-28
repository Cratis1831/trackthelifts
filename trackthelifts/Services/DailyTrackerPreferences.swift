//
//  DailyTrackerPreferences.swift
//  TrackTheLifts
//

import Foundation

/// Persists preferences for Pro daily trackers (hydration goal/unit, reminders, Apple Health weight sync).
@Observable
final class DailyTrackerPreferences {
    static let shared = DailyTrackerPreferences()

    @ObservationIgnored
    private let userDefaults: UserDefaults

    @ObservationIgnored
    private let waterUnitKey = "dailyWaterUnit"
    @ObservationIgnored
    private let dailyWaterGoalMLKey = "dailyWaterGoalML"
    @ObservationIgnored
    private let waterRemindersEnabledKey = "dailyWaterRemindersEnabled"
    @ObservationIgnored
    private let weightReminderEnabledKey = "dailyWeightReminderEnabled"
    @ObservationIgnored
    private let weightReminderHourKey = "dailyWeightReminderHour"
    @ObservationIgnored
    private let weightReminderMinuteKey = "dailyWeightReminderMinute"
    @ObservationIgnored
    private let healthKitWeightSyncEnabledKey = "healthKitWeightSyncEnabled"
    @ObservationIgnored
    private let lastHealthKitWeightSyncKey = "lastHealthKitWeightSyncDate"

    var waterUnit: WaterUnit {
        didSet {
            userDefaults.set(waterUnit.rawValue, forKey: waterUnitKey)
            Task { @MainActor in WatchConnectivityManager.shared.syncToWatch() }
        }
    }

    var dailyWaterGoalML: Double {
        didSet {
            userDefaults.set(dailyWaterGoalML, forKey: dailyWaterGoalMLKey)
            Task { @MainActor in WatchConnectivityManager.shared.syncToWatch() }
        }
    }

    var waterRemindersEnabled: Bool {
        didSet { userDefaults.set(waterRemindersEnabled, forKey: waterRemindersEnabledKey) }
    }

    var weightReminderEnabled: Bool {
        didSet { userDefaults.set(weightReminderEnabled, forKey: weightReminderEnabledKey) }
    }

    var weightReminderHour: Int {
        didSet { userDefaults.set(weightReminderHour, forKey: weightReminderHourKey) }
    }

    var weightReminderMinute: Int {
        didSet { userDefaults.set(weightReminderMinute, forKey: weightReminderMinuteKey) }
    }

    var healthKitWeightSyncEnabled: Bool {
        didSet { userDefaults.set(healthKitWeightSyncEnabled, forKey: healthKitWeightSyncEnabledKey) }
    }

    var lastHealthKitWeightSyncDate: Date? {
        didSet {
            if let lastHealthKitWeightSyncDate {
                userDefaults.set(lastHealthKitWeightSyncDate, forKey: lastHealthKitWeightSyncKey)
            } else {
                userDefaults.removeObject(forKey: lastHealthKitWeightSyncKey)
            }
        }
    }

    var weightReminderTime: Date {
        Calendar.current.date(
            from: DateComponents(hour: weightReminderHour, minute: weightReminderMinute)
        ) ?? .now
    }

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults

        if let raw = userDefaults.string(forKey: waterUnitKey), let unit = WaterUnit(rawValue: raw) {
            self.waterUnit = unit
        } else {
            self.waterUnit = WeightUnitPreference.shared.unit == .pounds ? .oz : .ml
        }

        let storedGoal = userDefaults.double(forKey: dailyWaterGoalMLKey)
        self.dailyWaterGoalML = storedGoal > 0 ? storedGoal : 2500

        self.waterRemindersEnabled = userDefaults.bool(forKey: waterRemindersEnabledKey)
        self.weightReminderEnabled = userDefaults.bool(forKey: weightReminderEnabledKey)
        self.weightReminderHour = userDefaults.object(forKey: weightReminderHourKey) as? Int ?? 7
        self.weightReminderMinute = userDefaults.object(forKey: weightReminderMinuteKey) as? Int ?? 30
        self.healthKitWeightSyncEnabled = userDefaults.bool(forKey: healthKitWeightSyncEnabledKey)
        self.lastHealthKitWeightSyncDate = userDefaults.object(forKey: lastHealthKitWeightSyncKey) as? Date
    }
}
