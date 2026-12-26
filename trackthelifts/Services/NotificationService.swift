//
//  NotificationService.swift
//  TrackTheLifts
//

import Foundation
import UserNotifications

/// Schedules a single repeating daily local notification reminding the user to log a workout.
@Observable
class NotificationService {
    static let shared = NotificationService()

    private static let reminderIdentifier = "dailyWorkoutReminder"

    @ObservationIgnored
    private let center = UNUserNotificationCenter.current()
    @ObservationIgnored
    private let userDefaults = UserDefaults.standard

    var remindersEnabled: Bool {
        didSet {
            userDefaults.set(remindersEnabled, forKey: "remindersEnabled")
        }
    }

    private(set) var reminderHour: Int {
        didSet {
            userDefaults.set(reminderHour, forKey: "reminderHour")
        }
    }

    private(set) var reminderMinute: Int {
        didSet {
            userDefaults.set(reminderMinute, forKey: "reminderMinute")
        }
    }

    private init() {
        self.remindersEnabled = userDefaults.bool(forKey: "remindersEnabled")
        self.reminderHour = userDefaults.object(forKey: "reminderHour") as? Int ?? 18
        self.reminderMinute = userDefaults.object(forKey: "reminderMinute") as? Int ?? 0
    }

    /// A `Date` (today, at the stored hour/minute) suitable for binding to a `DatePicker`.
    var reminderTime: Date {
        Calendar.current.date(
            from: DateComponents(hour: reminderHour, minute: reminderMinute)
        ) ?? .now
    }

    /// Requests notification authorization if not already determined. Returns whether reminders
    /// are actually allowed to be scheduled (i.e. authorized, not denied).
    func requestAuthorizationIfNeeded() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                print("Failed to request notification authorization: \(error)")
                return false
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func setReminderTime(hour: Int, minute: Int) {
        reminderHour = hour
        reminderMinute = minute
        if remindersEnabled {
            scheduleDailyReminder()
        }
    }

    func scheduleDailyReminder() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.reminderIdentifier])

        let content = UNMutableNotificationContent()
        content.title = "Time to work out!"
        content.body = "Log a workout today to keep your progress going."
        content.sound = .default

        let dateComponents = DateComponents(hour: reminderHour, minute: reminderMinute)
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(
            identifier: Self.reminderIdentifier,
            content: content,
            trigger: trigger
        )

        center.add(request) { error in
            if let error {
                print("Failed to schedule daily reminder: \(error)")
            }
        }
    }

    func cancelReminder() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.reminderIdentifier])
    }

    // MARK: - Pro Daily Tracker Reminders

    @discardableResult
    func syncSupplementReminder(for supplement: Supplement) async -> Bool {
        let identifier = "supplement.\(supplement.id.uuidString)"
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        guard supplement.reminderEnabled, !supplement.isArchived, !supplement.isDeleted else {
            return true
        }
        guard await requestAuthorizationIfNeeded() else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Time for \(supplement.name)"
        content.body = supplement.dosage.isEmpty
            ? "Log your daily supplement in ForgeLyte Lift."
            : "Take \(supplement.dosage) — stay consistent today."
        content.sound = .default

        var dateComponents = DateComponents()
        dateComponents.hour = supplement.reminderHour
        dateComponents.minute = supplement.reminderMinute

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        try? await center.add(request)
        return true
    }

    func removeSupplementReminder(id: UUID) {
        center.removePendingNotificationRequests(withIdentifiers: ["supplement.\(id.uuidString)"])
    }

    @discardableResult
    func syncWaterReminders(enabled: Bool) async -> Bool {
        let ids = ["water.10", "water.14", "water.18"]
        center.removePendingNotificationRequests(withIdentifiers: ids)

        guard enabled else { return true }
        guard await requestAuthorizationIfNeeded() else { return false }

        let schedule: [(id: String, hour: Int, title: String, body: String)] = [
            ("water.10", 10, "Hydration Check-In", "Grab a glass of water to keep your morning momentum going."),
            ("water.14", 14, "Afternoon Hydration", "Halfway through the day — log your water intake."),
            ("water.18", 18, "Evening Hydration", "Check in on your daily water goal before tonight."),
        ]

        for item in schedule {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default

            var dateComponents = DateComponents()
            dateComponents.hour = item.hour
            dateComponents.minute = 0

            let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
            let request = UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
            try? await center.add(request)
        }
        return true
    }

    @discardableResult
    func syncWeightReminder(enabled: Bool, hour: Int, minute: Int) async -> Bool {
        let id = "weight.daily"
        center.removePendingNotificationRequests(withIdentifiers: [id])

        guard enabled else { return true }
        guard await requestAuthorizationIfNeeded() else { return false }

        let content = UNMutableNotificationContent()
        content.title = "Morning Weigh-In"
        content.body = "Step on the scale and log today's weight for your weekly average."
        content.sound = .default

        var dateComponents = DateComponents()
        dateComponents.hour = hour
        dateComponents.minute = minute

        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try? await center.add(request)
        return true
    }
}
