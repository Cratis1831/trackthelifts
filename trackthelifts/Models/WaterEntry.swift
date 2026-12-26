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
}
