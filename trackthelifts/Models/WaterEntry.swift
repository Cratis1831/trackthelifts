//
//  WaterEntry.swift
//  TrackTheLifts
//

import Foundation
import SwiftData

enum WaterUnit: String, CaseIterable, Identifiable {
    case ml
    case oz

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .ml: return "ml"
        case .oz: return "fl oz"
        }
    }

    var shortSymbol: String {
        switch self {
        case .ml: return "ml"
        case .oz: return "oz"
        }
    }

    var title: String {
        switch self {
        case .ml: return "Milliliters (ml)"
        case .oz: return "Fluid Ounces (fl oz)"
        }
    }

    static let mlPerFluidOunce: Double = 29.5735295625

    func fromML(_ ml: Double) -> Double {
        switch self {
        case .ml: return ml
        case .oz: return ml / Self.mlPerFluidOunce
        }
    }

    func toML(_ value: Double) -> Double {
        switch self {
        case .ml: return value
        case .oz: return value * Self.mlPerFluidOunce
        }
    }

    func format(_ ml: Double, compact: Bool = false) -> String {
        switch self {
        case .ml:
            if compact && ml >= 1000 {
                return String(format: "%.2f L", ml / 1000.0)
            }
            return "\(Int(round(ml))) ml"
        case .oz:
            let oz = fromML(ml)
            return "\(Int(round(oz))) oz"
        }
    }

    var quickPresets: [(label: String, amountML: Double, icon: String)] {
        switch self {
        case .ml:
            return [
                ("+250 ml", 250, "cup.and.saucer.fill"),
                ("+500 ml", 500, "waterbottle.fill"),
                ("+750 ml", 750, "drop.fill"),
            ]
        case .oz:
            return [
                ("+8 oz", 8 * Self.mlPerFluidOunce, "cup.and.saucer.fill"),
                ("+16 oz", 16 * Self.mlPerFluidOunce, "waterbottle.fill"),
                ("+24 oz", 24 * Self.mlPerFluidOunce, "drop.fill"),
            ]
        }
    }

    var quickSubtractPreset: (label: String, amountML: Double) {
        switch self {
        case .ml:
            return ("−250 ml", 250)
        case .oz:
            return ("−8 oz", 8 * Self.mlPerFluidOunce)
        }
    }
}

/// All attributes carry default values for CloudKit compatibility.
@Model
final class WaterEntry {
    var id: UUID = UUID()
    var dayKey: String = ""
    var date: Date = Date.now
    var amountML: Double = 0
    var label: String = "Water"

    // CloudKit sync properties
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var isDeleted: Bool = false
    var cloudKitRecordID: String?
    var lastSyncDate: Date?

    init(
        id: UUID = UUID(),
        date: Date = .now,
        amountML: Double,
        label: String = "Water",
        createdAt: Date = .now,
        updatedAt: Date = .now,
        isDeleted: Bool = false,
        cloudKitRecordID: String? = nil,
        lastSyncDate: Date? = nil
    ) {
        self.id = id
        self.date = date
        self.dayKey = DateKey.string(from: date)
        self.amountML = amountML
        self.label = label
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDeleted = isDeleted
        self.cloudKitRecordID = cloudKitRecordID
        self.lastSyncDate = lastSyncDate
    }

    /// Subtracts `amountML` from today's hydration log by deleting or trimming the most recent
    /// `WaterEntry` rows first, keeping Today's Log and 7-day charts free of negative rows.
    @MainActor
    @discardableResult
    static func removeWater(
        amountML: Double,
        on date: Date = .now,
        in context: ModelContext
    ) -> Bool {
        guard amountML > 0 else { return false }
        let dayKey = DateKey.string(from: date)
        let descriptor = FetchDescriptor<WaterEntry>(
            predicate: #Predicate { !$0.isDeleted && $0.dayKey == dayKey },
            sortBy: [
                SortDescriptor(\.date, order: .reverse),
                SortDescriptor(\.createdAt, order: .reverse),
            ]
        )
        let todayEntries = (try? context.fetch(descriptor)) ?? []
        var remainingToRemove = amountML
        var didModify = false

        for entry in todayEntries where remainingToRemove > 0.5 {
            if entry.amountML <= remainingToRemove + 0.5 {
                remainingToRemove = max(0, remainingToRemove - entry.amountML)
                context.delete(entry)
                didModify = true
            } else {
                entry.amountML -= remainingToRemove
                entry.updatedAt = .now
                remainingToRemove = 0
                didModify = true
            }
        }

        if didModify {
            try? context.save()
        }
        return didModify
    }
}
