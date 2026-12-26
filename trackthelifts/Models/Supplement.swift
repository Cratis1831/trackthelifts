//
//  Supplement.swift
//  TrackTheLifts
//

import Foundation
import SwiftData
import SwiftUI

enum SupplementTimeOfDay: String, CaseIterable, Identifiable, Codable {
    case morning
    case afternoon
    case evening
    case anytime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morning: return "Morning"
        case .afternoon: return "Afternoon"
        case .evening: return "Evening"
        case .anytime: return "Anytime"
        }
    }

    var iconName: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .evening: return "moon.stars.fill"
        case .anytime: return "clock.fill"
        }
    }

    var sortIndex: Int {
        switch self {
        case .morning: return 0
        case .afternoon: return 1
        case .evening: return 2
        case .anytime: return 3
        }
    }

    var defaultReminderHour: Int {
        switch self {
        case .morning: return 8
        case .afternoon: return 13
        case .evening: return 21
        case .anytime: return 10
        }
    }
}

// All attributes carry default values and relationships are optional for CloudKit compatibility.
@Model
final class Supplement {
    var id: UUID = UUID()
    var name: String = ""
    var dosage: String = ""
    var timeOfDayRaw: String = SupplementTimeOfDay.morning.rawValue
    var iconName: String = "pills.fill"
    var colorHex: String = "#F59E0B"
    var notes: String = ""
    var reminderEnabled: Bool = false
    var reminderHour: Int = 8
    var reminderMinute: Int = 0
    var isArchived: Bool = false
    var sortOrder: Int = 0

    // CloudKit sync properties
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var isDeleted: Bool = false
    var cloudKitRecordID: String?
    var lastSyncDate: Date?

    @Relationship(deleteRule: .cascade, inverse: \SupplementLog.supplement)
    var logs: [SupplementLog]? = []

    init(
        id: UUID = UUID(),
        name: String,
        dosage: String = "",
        timeOfDay: SupplementTimeOfDay = .morning,
        iconName: String = "pills.fill",
        colorHex: String = "#F59E0B",
        notes: String = "",
        reminderEnabled: Bool = false,
        reminderHour: Int? = nil,
        reminderMinute: Int = 0,
        isArchived: Bool = false,
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isDeleted: Bool = false,
        cloudKitRecordID: String? = nil,
        lastSyncDate: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.dosage = dosage
        self.timeOfDayRaw = timeOfDay.rawValue
        self.iconName = iconName
        self.colorHex = colorHex
        self.notes = notes
        self.reminderEnabled = reminderEnabled
        self.reminderHour = reminderHour ?? timeOfDay.defaultReminderHour
        self.reminderMinute = reminderMinute
        self.isArchived = isArchived
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
        self.cloudKitRecordID = cloudKitRecordID
        self.lastSyncDate = lastSyncDate
        self.logs = []
    }

    var timeOfDay: SupplementTimeOfDay {
        get { SupplementTimeOfDay(rawValue: timeOfDayRaw) ?? .anytime }
        set { timeOfDayRaw = newValue.rawValue }
    }

    var accentColor: Color {
        Color.fromHex(colorHex)
    }

    var reminderDate: Date {
        var components = DateComponents()
        components.hour = reminderHour
        components.minute = reminderMinute
        return Calendar.current.date(from: components) ?? Date()
    }

    var formattedReminderTime: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: reminderDate)
    }

    var activeLogs: [SupplementLog] {
        (logs ?? []).filter { !$0.isDeleted }
    }

    func log(for dayKey: String) -> SupplementLog? {
        activeLogs.first { $0.dayKey == dayKey }
    }

    func isTaken(on dayKey: String) -> Bool {
        log(for: dayKey) != nil
    }

    var loggedDayKeys: Set<String> {
        Set(activeLogs.map(\.dayKey))
    }
}

@Model
final class SupplementLog {
    var id: UUID = UUID()
    var dayKey: String = ""
    var date: Date = Date.now
    var takenAt: Date = Date.now
    var supplement: Supplement?

    // CloudKit sync properties
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var isDeleted: Bool = false
    var cloudKitRecordID: String?
    var lastSyncDate: Date?

    init(
        id: UUID = UUID(),
        date: Date,
        takenAt: Date = .now,
        supplement: Supplement? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isDeleted: Bool = false,
        cloudKitRecordID: String? = nil,
        lastSyncDate: Date? = nil
    ) {
        self.id = id
        self.date = DateKey.startOfDay(for: date)
        self.dayKey = DateKey.string(from: date)
        self.takenAt = takenAt
        self.supplement = supplement
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
        self.cloudKitRecordID = cloudKitRecordID
        self.lastSyncDate = lastSyncDate
    }
}

struct SupplementPreset: Identifiable {
    var id: String { name }
    let name: String
    let dosage: String
    let timeOfDay: SupplementTimeOfDay
    let iconName: String
    let colorHex: String
    let notes: String

    static func remaining(excluding existingNames: [String]) -> [SupplementPreset] {
        let normalizedExisting = Set(
            existingNames.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        )
        return curated.filter { preset in
            !normalizedExisting.contains(preset.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
        }
    }

    static let curated: [SupplementPreset] = [
        SupplementPreset(name: "Creatine", dosage: "5 g", timeOfDay: .anytime, iconName: "bolt.fill", colorHex: "#10B981", notes: "Mix with water daily"),
        SupplementPreset(name: "Vitamin D3", dosage: "5000 IU", timeOfDay: .morning, iconName: "sun.max.fill", colorHex: "#F59E0B", notes: "Take with a meal"),
        SupplementPreset(name: "Omega-3", dosage: "2000 mg", timeOfDay: .morning, iconName: "drop.fill", colorHex: "#0EA5E9", notes: "EPA + DHA fish oil"),
        SupplementPreset(name: "Magnesium Glycinate", dosage: "400 mg", timeOfDay: .evening, iconName: "moon.stars.fill", colorHex: "#8B5CF6", notes: "30–60 min before bed"),
        SupplementPreset(name: "Electrolytes", dosage: "1 packet", timeOfDay: .afternoon, iconName: "humidity.fill", colorHex: "#06B6D4", notes: "Sodium, potassium, magnesium"),
        SupplementPreset(name: "Zinc", dosage: "15 mg", timeOfDay: .afternoon, iconName: "shield.fill", colorHex: "#EC4899", notes: "Best taken with food"),
        SupplementPreset(name: "Vitamin B12", dosage: "1000 mcg", timeOfDay: .morning, iconName: "sparkles", colorHex: "#EF4444", notes: "Energy & focus"),
        SupplementPreset(name: "Probiotic", dosage: "1 capsule", timeOfDay: .morning, iconName: "leaf.fill", colorHex: "#22C55E", notes: "Daily gut health"),
    ]

    static let curatedSwatches: [String] = [
        "#F59E0B", "#10B981", "#0EA5E9", "#8B5CF6",
        "#EC4899", "#EF4444", "#06B6D4", "#22C55E",
    ]

    static let supplementIcons: [String] = [
        "pills.fill", "cross.case.fill", "bolt.fill", "sun.max.fill",
        "drop.fill", "moon.stars.fill", "shield.fill", "sparkles",
        "humidity.fill", "leaf.fill", "heart.fill", "flame.fill",
    ]
}

extension Color {
    static func fromHex(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&int) else {
            return .appAccent
        }
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            return .appAccent
        }
        return Color(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: 1
        )
    }
}
