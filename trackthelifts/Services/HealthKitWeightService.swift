//
//  HealthKitWeightService.swift
//  TrackTheLifts
//

import Foundation
import HealthKit
import SwiftData

struct HealthKitBodyWeightSample: Equatable {
    let uuid: UUID
    let date: Date
    let weightKg: Double
}

enum HealthKitWeightMergeAction: Equatable {
    case insert(dayKey: String, sample: HealthKitBodyWeightSample)
    case updateExistingHealthSample(entryID: UUID, sample: HealthKitBodyWeightSample)
}

/// Pure reconciliation rules for merging Apple Health body mass samples with local `BodyWeightEntry` rows.
/// - Collapses multiple HealthKit samples on the same day to the latest reading.
/// - Never duplicates an entry whose `healthKitSampleUUID` is already stored.
/// - Never overwrites a manual weigh-in the user logged on that day.
enum HealthKitWeightSyncPolicy {
    struct ExistingRecord {
        let id: UUID
        let dayKey: String
        let source: BodyWeightSource
        let healthKitSampleUUID: UUID?
        let weightKg: Double
    }

    static func shouldSync(
        isEnabled: Bool,
        isHealthDataAvailable: Bool,
        hasProAccess: Bool
    ) -> Bool {
        isEnabled && isHealthDataAvailable && hasProAccess
    }

    static func latestSamplePerDay(
        from samples: [HealthKitBodyWeightSample],
        calendar: Calendar = .current
    ) -> [(dayKey: String, sample: HealthKitBodyWeightSample)] {
        var latestByDay: [String: HealthKitBodyWeightSample] = [:]
        for sample in samples where sample.weightKg > 0 {
            let key = DateKey.string(from: sample.date, calendar: calendar)
            if let existing = latestByDay[key] {
                if sample.date > existing.date {
                    latestByDay[key] = sample
                }
            } else {
                latestByDay[key] = sample
            }
        }
        return latestByDay
            .map { (dayKey: $0.key, sample: $0.value) }
            .sorted { $0.sample.date < $1.sample.date }
    }

    static func reconcile(
        samples: [HealthKitBodyWeightSample],
        existing: [ExistingRecord],
        calendar: Calendar = .current
    ) -> [HealthKitWeightMergeAction] {
        let existingUUIDs = Set(existing.compactMap(\.healthKitSampleUUID))
        let existingByDay = Dictionary(grouping: existing, by: \.dayKey)
        let dailySamples = latestSamplePerDay(from: samples, calendar: calendar)

        var actions: [HealthKitWeightMergeAction] = []
        for item in dailySamples {
            if existingUUIDs.contains(item.sample.uuid) {
                continue
            }

            if let sameDay = existingByDay[item.dayKey], !sameDay.isEmpty {
                // Keep manual weigh-ins untouched; only update an Apple Health-sourced entry for that day.
                if sameDay.contains(where: { $0.source == .manual }) {
                    continue
                }
                if let healthEntry = sameDay.first(where: { $0.source == .appleHealth }) {
                    if abs(healthEntry.weightKg - item.sample.weightKg) > 0.01
                        || healthEntry.healthKitSampleUUID != item.sample.uuid {
                        actions.append(.updateExistingHealthSample(entryID: healthEntry.id, sample: item.sample))
                    }
                }
            } else {
                actions.append(.insert(dayKey: item.dayKey, sample: item.sample))
            }
        }

        return actions
    }
}

@MainActor
final class HealthKitWeightService {
    static let shared = HealthKitWeightService()

    private let store: HKHealthStore?
    private let preferences: DailyTrackerPreferences

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    var canWriteBodyMass: Bool {
        guard isHealthDataAvailable,
              let store,
              let bodyMassType = HKQuantityType.quantityType(forIdentifier: .bodyMass) else {
            return false
        }
        return store.authorizationStatus(for: bodyMassType) == .sharingAuthorized
    }

    init(
        preferences: DailyTrackerPreferences = .shared,
        store: HKHealthStore? = HKHealthStore.isHealthDataAvailable() ? HKHealthStore() : nil
    ) {
        self.preferences = preferences
        self.store = store
    }

    /// Requests two-way Body Mass access (read + write). Because Apple Health does not reveal
    /// read permission status for privacy reasons, succeeding without error enables sync so reads
    /// still work even if the user leaves write permission off.
    func enableSync() async -> Bool {
        guard isHealthDataAvailable,
              let store,
              let bodyMassType = HKQuantityType.quantityType(forIdentifier: .bodyMass) else {
            preferences.healthKitWeightSyncEnabled = false
            return false
        }

        do {
            try await store.requestAuthorization(toShare: [bodyMassType], read: [bodyMassType])
            preferences.healthKitWeightSyncEnabled = true
            return true
        } catch {
            print("HealthKit weight authorization failed: \(error)")
            preferences.healthKitWeightSyncEnabled = false
            return false
        }
    }

    func disableSync() {
        preferences.healthKitWeightSyncEnabled = false
    }

    /// Imports recent body-mass readings from Apple Health into SwiftData without duplicating or
    /// overwriting manual entries. Returns the number of inserted or updated entries.
    @discardableResult
    func syncFromAppleHealth(
        in context: ModelContext,
        hasProAccess: Bool = true,
        lookbackDays: Int = 365
    ) async -> Int {
        guard HealthKitWeightSyncPolicy.shouldSync(
            isEnabled: preferences.healthKitWeightSyncEnabled,
            isHealthDataAvailable: isHealthDataAvailable,
            hasProAccess: hasProAccess
        ) else { return 0 }

        guard let store,
              let bodyMassType = HKQuantityType.quantityType(forIdentifier: .bodyMass) else {
            return 0
        }

        let startDate = Calendar.current.date(byAdding: .day, value: -lookbackDays, to: .now) ?? .distantPast
        let predicate = HKQuery.predicateForSamples(withStart: startDate, end: .now, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: bodyMassType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )

        do {
            let hkSamples = try await descriptor.result(for: store)
            let samples = hkSamples.map { sample in
                HealthKitBodyWeightSample(
                    uuid: sample.uuid,
                    date: sample.startDate,
                    weightKg: sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
                )
            }

            let allEntries = try context.fetch(
                FetchDescriptor<BodyWeightEntry>(predicate: #Predicate { !$0.isDeleted })
            )
            let existingByID = Dictionary(uniqueKeysWithValues: allEntries.map { ($0.id, $0) })
            let existingRecords = allEntries.map {
                HealthKitWeightSyncPolicy.ExistingRecord(
                    id: $0.id,
                    dayKey: $0.dayKey,
                    source: $0.source,
                    healthKitSampleUUID: $0.healthKitSampleUUID,
                    weightKg: $0.weightKg
                )
            }

            let actions = HealthKitWeightSyncPolicy.reconcile(samples: samples, existing: existingRecords)
            for action in actions {
                switch action {
                case let .insert(dayKey, sample):
                    let entry = BodyWeightEntry(
                        date: sample.date,
                        weightKg: sample.weightKg,
                        source: .appleHealth,
                        healthKitSampleUUID: sample.uuid
                    )
                    entry.dayKey = dayKey
                    context.insert(entry)
                case let .updateExistingHealthSample(entryID, sample):
                    if let entry = existingByID[entryID] {
                        entry.weightKg = sample.weightKg
                        entry.healthKitSampleUUID = sample.uuid
                        entry.updatedAt = .now
                    }
                }
            }

            if !actions.isEmpty {
                try context.save()
            }
            preferences.lastHealthKitWeightSyncDate = .now
            return actions.count
        } catch {
            print("Failed to sync body weight from Apple Health: \(error)")
            return 0
        }
    }

    /// Writes a manual weigh-in back to Apple Health when two-way sync is enabled and authorized.
    func saveManualEntryToAppleHealth(_ entry: BodyWeightEntry) async {
        guard preferences.healthKitWeightSyncEnabled,
              canWriteBodyMass,
              let store,
              let bodyMassType = HKQuantityType.quantityType(forIdentifier: .bodyMass) else {
            return
        }

        // If editing an entry that was previously exported by this app, replace its Health sample.
        if let existingUUID = entry.healthKitSampleUUID, entry.source == .manual {
            await deleteSampleIfOwned(uuid: existingUUID)
        }

        let quantity = HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: entry.weightKg)
        let sampleDate = Calendar.current.isDateInToday(entry.date) ? Date.now : entry.date
        let sample = HKQuantitySample(
            type: bodyMassType,
            quantity: quantity,
            start: sampleDate,
            end: sampleDate,
            metadata: [
                HKMetadataKeySyncIdentifier: entry.id.uuidString,
                HKMetadataKeySyncVersion: Int(Date.now.timeIntervalSince1970),
            ]
        )

        do {
            try await store.save(sample)
            entry.healthKitSampleUUID = sample.uuid
            entry.updatedAt = .now
        } catch {
            print("Failed to save body weight to Apple Health: \(error)")
        }
    }

    func deleteSampleIfOwned(uuid: UUID) async {
        guard isHealthDataAvailable,
              let store,
              let bodyMassType = HKQuantityType.quantityType(forIdentifier: .bodyMass) else {
            return
        }

        do {
            let predicate = HKQuery.predicateForObject(with: uuid)
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: bodyMassType, predicate: predicate)],
                sortDescriptors: []
            )
            let samples = try await descriptor.result(for: store)
            guard !samples.isEmpty else { return }
            try await store.delete(samples)
        } catch {
            // HealthKit only permits deleting samples created by this app; ignore errors for third-party samples.
            print("Skipped deleting Apple Health body weight sample: \(error)")
        }
    }
}
