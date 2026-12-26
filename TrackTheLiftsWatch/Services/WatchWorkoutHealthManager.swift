//
//  WatchWorkoutHealthManager.swift
//  TrackTheLiftsWatch
//

import Foundation
import HealthKit

struct WatchHealthSummary: Equatable {
    var averageHeartRate: Double?
    var activeCalories: Double
    var healthKitWorkoutUUID: UUID?
}

/// Runs an `HKWorkoutSession` + `HKLiveWorkoutBuilder` during active Watch workouts.
/// Keeps the Watch app frontmost on wrist raise, captures live heart rate & active calories,
/// and saves a Traditional Strength Training workout to Apple Health when finished.
@Observable
@MainActor
final class WatchWorkoutHealthManager: NSObject {
    static let shared = WatchWorkoutHealthManager()

    private(set) var isSessionRunning = false
    private(set) var heartRate: Double?
    private(set) var activeCalories: Double = 0

    @ObservationIgnored
    private let healthStore: HKHealthStore? = HKHealthStore.isHealthDataAvailable() ? HKHealthStore() : nil
    @ObservationIgnored
    private var workoutSession: HKWorkoutSession?
    @ObservationIgnored
    private var workoutBuilder: HKLiveWorkoutBuilder?
    @ObservationIgnored
    private var heartRateSamples: [Double] = []

    private override init() {
        super.init()
    }

    var averageHeartRate: Double? {
        guard !heartRateSamples.isEmpty else { return heartRate }
        return heartRateSamples.reduce(0, +) / Double(heartRateSamples.count)
    }

    func startSessionIfAuthorized(workoutID: UUID, title: String, startDate: Date = .now) async {
        guard let healthStore else { return }
        guard workoutSession == nil else { return }

        let typesToShare: Set<HKSampleType> = [
            HKObjectType.workoutType(),
        ]
        var typesToRead: Set<HKObjectType> = []
        if let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            typesToRead.insert(hrType)
        }
        if let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) {
            typesToRead.insert(energyType)
        }

        do {
            try await healthStore.requestAuthorization(toShare: typesToShare, read: typesToRead)
        } catch {
            print("Watch HealthKit authorization error: \(error)")
            return
        }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor

        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(
                healthStore: healthStore,
                workoutConfiguration: configuration
            )

            session.delegate = self
            builder.delegate = self

            self.workoutSession = session
            self.workoutBuilder = builder
            self.heartRate = nil
            self.activeCalories = 0
            self.heartRateSamples = []

            session.startActivity(with: startDate)
            try await builder.beginCollection(at: startDate)

            var metadata: [String: Any] = [
                HKMetadataKeyIndoorWorkout: true,
                HKMetadataKeyWorkoutBrandName: "ForgeLyte Lift",
                HKMetadataKeySyncIdentifier: workoutID.uuidString,
                HKMetadataKeySyncVersion: 1,
            ]
            let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedTitle.isEmpty {
                metadata["ForgeLyteWorkoutTitle"] = trimmedTitle
            }
            try await builder.addMetadata(metadata)

            self.isSessionRunning = true
        } catch {
            print("Failed to start Watch HKWorkoutSession: \(error)")
            cleanupSession()
        }
    }

    func finishSession(endDate: Date = .now) async -> WatchHealthSummary {
        let avgHR = averageHeartRate
        let calories = activeCalories

        guard let session = workoutSession, let builder = workoutBuilder else {
            cleanupSession()
            return WatchHealthSummary(
                averageHeartRate: avgHR,
                activeCalories: calories,
                healthKitWorkoutUUID: nil
            )
        }

        session.end()

        var savedUUID: UUID?
        do {
            try await builder.endCollection(at: endDate)
            if let savedWorkout = try await builder.finishWorkout() {
                savedUUID = savedWorkout.uuid
            }
        } catch {
            print("Failed to finish Watch HKWorkout: \(error)")
        }

        cleanupSession()
        return WatchHealthSummary(
            averageHeartRate: avgHR,
            activeCalories: calories,
            healthKitWorkoutUUID: savedUUID
        )
    }

    func discardSession() {
        workoutSession?.end()
        workoutBuilder?.discardWorkout()
        cleanupSession()
    }

    private func cleanupSession() {
        workoutSession = nil
        workoutBuilder = nil
        isSessionRunning = false
        heartRate = nil
        activeCalories = 0
        heartRateSamples = []
    }

    private func updateStatistics(_ statistics: HKStatistics?) {
        guard let statistics else { return }

        switch statistics.quantityType {
        case HKQuantityType.quantityType(forIdentifier: .heartRate):
            let bpmUnit = HKUnit.count().unitDivided(by: .minute())
            if let value = statistics.mostRecentQuantity()?.doubleValue(for: bpmUnit), value > 0 {
                heartRate = value
                heartRateSamples.append(value)
            }

        case HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned):
            let kcalUnit = HKUnit.kilocalorie()
            if let value = statistics.sumQuantity()?.doubleValue(for: kcalUnit) {
                activeCalories = value
            }

        default:
            break
        }
    }
}

extension WatchWorkoutHealthManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        Task { @MainActor in
            self.isSessionRunning = (toState == .running)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        print("Watch HKWorkoutSession failed: \(error)")
        Task { @MainActor in
            self.isSessionRunning = false
        }
    }
}

extension WatchWorkoutHealthManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        for type in collectedTypes {
            guard let quantityType = type as? HKQuantityType else { continue }
            let statistics = workoutBuilder.statistics(for: quantityType)
            Task { @MainActor in
                self.updateStatistics(statistics)
            }
        }
    }
}
