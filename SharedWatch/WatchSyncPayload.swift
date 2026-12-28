//
//  WatchSyncPayload.swift
//  TrackTheLifts
//

import Foundation

/// Shared constants for WatchConnectivity messaging and Watch app <-> Widget App Group storage.
enum WatchSyncConstants {
    static let appGroupID = "group.com.ashkansdev.track-the-lifts.watch"
    static let snapshotKey = "watchSyncSnapshotData"
    static let commandKey = "watchSyncCommandData"
    static let widgetStateKey = "watchWidgetSharedStateData"
    static let deepLinkScheme = "forgelytewatch"
}

// MARK: - Entitlements & Preferences (Free vs Pro)

/// Resolved Free vs Pro capabilities synced from iPhone's RevenueCatService.
/// Core workout logging, routines, rest timer, and Watch <-> iPhone sync are Free.
/// Pro unlocks accent themes, RPE/RIR effort tracking, supersets, and Daily quick-actions.
struct WatchEntitlements: Codable, Equatable {
    var isPro: Bool
    var canUseAccentThemes: Bool
    var canUseEffortTracking: Bool
    var canUseSupersets: Bool
    var canUseHydrationTracking: Bool
    var canUseSupplementTracking: Bool

    static let free = WatchEntitlements(
        isPro: false,
        canUseAccentThemes: false,
        canUseEffortTracking: false,
        canUseSupersets: false,
        canUseHydrationTracking: false,
        canUseSupplementTracking: false
    )

    static let pro = WatchEntitlements(
        isPro: true,
        canUseAccentThemes: true,
        canUseEffortTracking: true,
        canUseSupersets: true,
        canUseHydrationTracking: true,
        canUseSupplementTracking: true
    )

    var hasAnyDailyAccess: Bool {
        canUseHydrationTracking || canUseSupplementTracking
    }
}

struct WatchPreferences: Codable, Equatable {
    var accentThemeRaw: String
    var weightUnitRaw: String
    var restTimerDurationSeconds: TimeInterval
    var intensityModeRaw: String
    var timerHapticsEnabled: Bool
    var waterUnitRaw: String
    var dailyWaterGoalML: Double

    static let `default` = WatchPreferences(
        accentThemeRaw: "indigo",
        weightUnitRaw: "lbs",
        restTimerDurationSeconds: 90,
        intensityModeRaw: "none",
        timerHapticsEnabled: true,
        waterUnitRaw: "oz",
        dailyWaterGoalML: 2500
    )

    var isKilograms: Bool {
        weightUnitRaw == "kg"
    }

    var weightUnitLabel: String {
        isKilograms ? "kg" : "lbs"
    }

    /// Standard quick weight step in the gym (5 lbs or 2.5 kg).
    var standardWeightStep: Double {
        isKilograms ? 2.5 : 5.0
    }

    /// Fine weight step for micro-loading / dumbbells (2.5 lbs or 1.0 kg).
    var fineWeightStep: Double {
        isKilograms ? 1.0 : 2.5
    }

    /// Resolved accent theme respecting Free vs Pro access.
    func effectiveAccentThemeRaw(entitlements: WatchEntitlements) -> String {
        entitlements.canUseAccentThemes ? accentThemeRaw : "indigo"
    }

    /// Resolved effort mode ("none", "rpe", "rir") respecting Free vs Pro access.
    func effectiveIntensityModeRaw(entitlements: WatchEntitlements) -> String {
        entitlements.canUseEffortTracking ? intensityModeRaw : "none"
    }
}

// MARK: - Routines & Exercise Library

struct WatchRoutineExercise: Codable, Equatable, Identifiable {
    var id: UUID
    var exerciseID: UUID
    var exerciseName: String
    var order: Int
    var targetSets: Int
    var targetReps: Int
    var targetWeight: Double
    var supersetGroupID: UUID?
}

struct WatchRoutineSummary: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var isStarter: Bool
    var exercises: [WatchRoutineExercise]

    var exerciseCount: Int { exercises.count }
    var totalTargetSets: Int {
        exercises.reduce(0) { $0 + max($1.targetSets, 1) }
    }
}

struct WatchExerciseItem: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var categoryRaw: String
    var bodypartName: String?
}

// MARK: - Active Workout State

struct WatchSetSnapshot: Codable, Equatable, Identifiable {
    var id: UUID
    var exerciseID: UUID
    var exerciseName: String
    var order: Int
    var exerciseOrder: Int
    var weight: Double
    var reps: Int
    var isCompleted: Bool
    var setTypeRaw: String
    var intensityMetricRaw: String?
    var intensityValue: Double?
    var supersetGroupID: UUID?
    var previousSummary: String?

    var setBadgeText: String? {
        switch setTypeRaw {
        case "warmup": return "W"
        case "failure": return "F"
        default: return nil
        }
    }
}

struct WatchWorkoutState: Codable, Equatable, Identifiable {
    var id: UUID
    var title: String
    var startedAt: Date
    var updatedAt: Date
    var sets: [WatchSetSnapshot]
    /// `true` when originated on or mirrored from iPhone; `false` when started standalone on Watch.
    var isMirroredFromPhone: Bool

    struct ExerciseGroup: Identifiable, Equatable {
        var id: String { "\(exerciseID.uuidString)-\(exerciseName)" }
        let exerciseID: UUID
        let exerciseName: String
        let exerciseOrder: Int
        let supersetGroupID: UUID?
        let sets: [WatchSetSnapshot]

        var completedCount: Int { sets.filter(\.isCompleted).count }
        var isAllCompleted: Bool { !sets.isEmpty && completedCount == sets.count }
    }

    var exerciseGroups: [ExerciseGroup] {
        let grouped = Dictionary(grouping: sets, by: \.exerciseName)
        return grouped.compactMap { name, groupSets in
            let sortedSets = groupSets.sorted { $0.order < $1.order }
            guard let first = sortedSets.first else { return nil }
            let minOrder = sortedSets.map(\.exerciseOrder).min() ?? 0
            return ExerciseGroup(
                exerciseID: first.exerciseID,
                exerciseName: name,
                exerciseOrder: minOrder,
                supersetGroupID: first.supersetGroupID,
                sets: sortedSets
            )
        }
        .sorted { lhs, rhs in
            if lhs.exerciseOrder != rhs.exerciseOrder {
                return lhs.exerciseOrder < rhs.exerciseOrder
            }
            return lhs.exerciseName.localizedCaseInsensitiveCompare(rhs.exerciseName) == .orderedAscending
        }
    }

    var completedSetCount: Int {
        sets.filter(\.isCompleted).count
    }

    var totalSetCount: Int {
        sets.count
    }

    var totalVolume: Double {
        sets.filter(\.isCompleted).reduce(0) { $0 + ($1.weight * Double($1.reps)) }
    }

    /// Finds the next incomplete set, honoring Pro superset alternation when `supersetsEnabled` is true.
    func nextSetID(after completedSetID: UUID, supersetsEnabled: Bool) -> UUID? {
        guard let currentSet = sets.first(where: { $0.id == completedSetID }) else {
            return firstIncompleteSetID()
        }

        // Pro Superset flow: if this exercise is paired in a superset, jump to the partner
        // exercise's next incomplete set first so the lifter flows smoothly A1 -> A2 -> A1 -> A2.
        if supersetsEnabled, let supersetID = currentSet.supersetGroupID {
            let partnerSets = sets
                .filter { $0.supersetGroupID == supersetID && $0.exerciseName != currentSet.exerciseName && !$0.isCompleted }
                .sorted { $0.order < $1.order }
            if let partnerNext = partnerSets.first {
                return partnerNext.id
            }
        }

        // Next incomplete set in the same exercise
        let sameExerciseNext = sets
            .filter { $0.exerciseName == currentSet.exerciseName && !$0.isCompleted && $0.order > currentSet.order }
            .sorted { $0.order < $1.order }
            .first
        if let sameExerciseNext {
            return sameExerciseNext.id
        }

        // Otherwise first incomplete set in the workout in exercise order
        return firstIncompleteSetID()
    }

    func firstIncompleteSetID() -> UUID? {
        for group in exerciseGroups {
            if let next = group.sets.first(where: { !$0.isCompleted }) {
                return next.id
            }
        }
        return exerciseGroups.first?.sets.first?.id
    }

    /// Instantiates a standalone Watch workout from a synced routine.
    static func fromRoutine(
        _ routine: WatchRoutineSummary,
        workoutID: UUID = UUID(),
        startedAt: Date = .now,
        supersetsEnabled: Bool
    ) -> WatchWorkoutState {
        var copiedSupersetIDs: [UUID: UUID] = [:]
        var allSets: [WatchSetSnapshot] = []

        for (exerciseIndex, item) in routine.exercises.sorted(by: { $0.order < $1.order }).enumerated() {
            let groupID: UUID? = supersetsEnabled ? item.supersetGroupID.map { oldID in
                if let existing = copiedSupersetIDs[oldID] { return existing }
                let fresh = UUID()
                copiedSupersetIDs[oldID] = fresh
                return fresh
            } : nil

            let count = max(item.targetSets, 1)
            for setIndex in 0..<count {
                allSets.append(WatchSetSnapshot(
                    id: UUID(),
                    exerciseID: item.exerciseID,
                    exerciseName: item.exerciseName,
                    order: setIndex,
                    exerciseOrder: exerciseIndex,
                    weight: item.targetWeight,
                    reps: item.targetReps,
                    isCompleted: false,
                    setTypeRaw: "working",
                    intensityMetricRaw: nil,
                    intensityValue: nil,
                    supersetGroupID: groupID,
                    previousSummary: nil
                ))
            }
        }

        return WatchWorkoutState(
            id: workoutID,
            title: routine.name,
            startedAt: startedAt,
            updatedAt: startedAt,
            sets: allSets,
            isMirroredFromPhone: false
        )
    }
}

// MARK: - Rest Timer State

struct WatchRestTimerState: Codable, Equatable {
    var endDate: Date
    var exerciseName: String
    var totalDuration: TimeInterval

    var isRunning: Bool {
        endDate > Date()
    }

    var remainingSeconds: TimeInterval {
        max(0, endDate.timeIntervalSinceNow)
    }
}

// MARK: - Pro Daily Trackers Snapshot

struct WatchSupplementItem: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var dosage: String
    var timeOfDayRaw: String
    var iconName: String
    var colorHex: String
    var isTakenToday: Bool
}

struct WatchDailySnapshot: Codable, Equatable {
    var dayKey: String
    var todayWaterML: Double
    var dailyWaterGoalML: Double
    var waterUnitRaw: String
    var supplements: [WatchSupplementItem]

    var waterProgress: Double {
        guard dailyWaterGoalML > 0 else { return 0 }
        return min(todayWaterML / dailyWaterGoalML, 1.0)
    }

    var supplementsTakenCount: Int {
        supplements.filter(\.isTakenToday).count
    }

    var isOunces: Bool {
        waterUnitRaw == "oz"
    }

    var quickPourPresets: [(label: String, amountML: Double)] {
        if isOunces {
            let mlPerOz = 29.5735295625
            return [
                ("+8 oz", 8 * mlPerOz),
                ("+16 oz", 16 * mlPerOz),
                ("+24 oz", 24 * mlPerOz),
            ]
        } else {
            return [
                ("+250 ml", 250),
                ("+500 ml", 500),
                ("+750 ml", 750),
            ]
        }
    }

    var quickSubtractAmountML: Double {
        quickPourPresets.first?.amountML ?? (isOunces ? 8 * 29.5735295625 : 250)
    }

    func formattedWater(_ ml: Double) -> String {
        if isOunces {
            let oz = ml / 29.5735295625
            return "\(Int(round(oz))) oz"
        } else {
            if ml >= 1000 {
                return String(format: "%.1f L", ml / 1000.0)
            }
            return "\(Int(round(ml))) ml"
        }
    }
}

// MARK: - Pending Daily Mutation Reconciliation (Prevents Rapid-Tap Flicker)

enum WatchPendingDailyMutationKind: Codable, Equatable {
    case addWater(Double)
    case removeWater(Double)
    case toggleSupplement(UUID, Bool)
}

struct WatchPendingDailyMutation: Codable, Equatable {
    var envelopeID: UUID
    var kind: WatchPendingDailyMutationKind
    var sentAt: Date
}

enum WatchDailyReconciler {
    /// Applies unacknowledged Watch mutations on top of the latest iPhone baseline so rapid
    /// taps on Watch never bounce backwards when an earlier command's snapshot arrives first.
    static func resolve(
        baseline: WatchDailySnapshot?,
        pending: [WatchPendingDailyMutation],
        defaultGoalML: Double,
        defaultWaterUnitRaw: String,
        fallbackDayKey: String
    ) -> WatchDailySnapshot? {
        guard baseline != nil || !pending.isEmpty else { return nil }
        var resolved = baseline ?? WatchDailySnapshot(
            dayKey: fallbackDayKey,
            todayWaterML: 0,
            dailyWaterGoalML: defaultGoalML,
            waterUnitRaw: defaultWaterUnitRaw,
            supplements: []
        )

        for mutation in pending {
            switch mutation.kind {
            case .addWater(let amountML):
                resolved.todayWaterML += amountML
            case .removeWater(let amountML):
                resolved.todayWaterML = max(0, resolved.todayWaterML - amountML)
            case .toggleSupplement(let suppID, let isTaken):
                if let idx = resolved.supplements.firstIndex(where: { $0.id == suppID }) {
                    resolved.supplements[idx].isTakenToday = isTaken
                }
            }
        }
        return resolved
    }

    static func prune(
        pending: [WatchPendingDailyMutation],
        acknowledgedIDs: Set<UUID>,
        now: Date = .now,
        maxAge: TimeInterval = 20
    ) -> [WatchPendingDailyMutation] {
        pending.filter { mutation in
            !acknowledgedIDs.contains(mutation.envelopeID)
                && now.timeIntervalSince(mutation.sentAt) < maxAge
        }
    }
}

// MARK: - Full Snapshot (iPhone -> Watch)

struct WatchSyncSnapshot: Codable, Equatable {
    var timestamp: Date
    var entitlements: WatchEntitlements
    var preferences: WatchPreferences
    var routines: [WatchRoutineSummary]
    var exercises: [WatchExerciseItem]
    var activeWorkout: WatchWorkoutState?
    var restTimer: WatchRestTimerState?
    var daily: WatchDailySnapshot?
    /// Recent `WatchCommandEnvelope.id` values already committed by iPhone, so Watch can drop
    /// acknowledged optimistic edits while keeping still-in-flight taps intact.
    var acknowledgedCommandIDs: [UUID]?

    static let empty = WatchSyncSnapshot(
        timestamp: .distantPast,
        entitlements: .free,
        preferences: .default,
        routines: [],
        exercises: [],
        activeWorkout: nil,
        restTimer: nil,
        daily: nil,
        acknowledgedCommandIDs: nil
    )

    func encodedDictionary() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return [WatchSyncConstants.snapshotKey: data]
    }

    static func decode(from dictionary: [String: Any]) -> WatchSyncSnapshot? {
        guard let data = dictionary[WatchSyncConstants.snapshotKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchSyncSnapshot.self, from: data)
    }
}

// MARK: - Commands (Watch -> iPhone)

struct WatchSetUpdate: Codable, Equatable {
    var setID: UUID
    var exerciseID: UUID
    var exerciseName: String
    var order: Int
    var exerciseOrder: Int
    var weight: Double
    var reps: Int
    var isCompleted: Bool
    var setTypeRaw: String
    var intensityMetricRaw: String?
    var intensityValue: Double?
    var supersetGroupID: UUID?
}

struct WatchCommandEnvelope: Codable, Equatable {
    var id: UUID
    var sentAt: Date
    var command: WatchCommand

    init(id: UUID = UUID(), sentAt: Date = .now, command: WatchCommand) {
        self.id = id
        self.sentAt = sentAt
        self.command = command
    }

    func encodedDictionary() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return [WatchSyncConstants.commandKey: data]
    }

    static func decode(from dictionary: [String: Any]) -> WatchCommandEnvelope? {
        guard let data = dictionary[WatchSyncConstants.commandKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchCommandEnvelope.self, from: data)
    }
}

enum WatchCommand: Codable, Equatable {
    case requestSync
    case startWorkout(workout: WatchWorkoutState)
    case updateSet(workoutID: UUID, update: WatchSetUpdate)
    case addSet(workoutID: UUID, set: WatchSetSnapshot)
    case deleteSet(workoutID: UUID, setID: UUID)
    case addExercise(workoutID: UUID, set: WatchSetSnapshot)
    case finishWorkout(workout: WatchWorkoutState, completedAt: Date, healthKitWorkoutUUID: UUID?)
    case cancelWorkout(workoutID: UUID)
    case startRestTimer(endDate: Date, exerciseName: String, duration: TimeInterval)
    case adjustRestTimer(endDate: Date)
    case cancelRestTimer
    case logWater(entryID: UUID, amountML: Double, date: Date)
    case removeWater(amountML: Double, date: Date)
    case toggleSupplement(supplementID: UUID, date: Date, isTaken: Bool)
}

// MARK: - Watch Widget / Complication Shared State

struct WatchWidgetSharedState: Codable, Equatable {
    var accentThemeRaw: String
    var isPro: Bool
    var isWorkoutActive: Bool
    var activeWorkoutTitle: String?
    var currentExerciseName: String?
    var completedSets: Int
    var totalSets: Int
    var restTimerEndDate: Date?
    var restTimerDuration: TimeInterval?
    var todayWaterML: Double?
    var dailyWaterGoalML: Double?
    var waterUnitRaw: String
    var supplementsTaken: Int?
    var supplementsTotal: Int?
    var updatedAt: Date

    static let placeholder = WatchWidgetSharedState(
        accentThemeRaw: "indigo",
        isPro: false,
        isWorkoutActive: false,
        activeWorkoutTitle: nil,
        currentExerciseName: nil,
        completedSets: 0,
        totalSets: 0,
        restTimerEndDate: nil,
        restTimerDuration: nil,
        todayWaterML: nil,
        dailyWaterGoalML: nil,
        waterUnitRaw: "oz",
        supplementsTaken: nil,
        supplementsTotal: nil,
        updatedAt: .now
    )

    var hasActiveRestTimer: Bool {
        guard let endDate = restTimerEndDate else { return false }
        return endDate > Date()
    }

    var restTimerStartDate: Date? {
        guard let endDate = restTimerEndDate, let duration = restTimerDuration, duration > 0 else {
            return nil
        }
        return endDate.addingTimeInterval(-duration)
    }

    var workoutProgress: Double {
        guard totalSets > 0 else { return 0 }
        return min(Double(completedSets) / Double(totalSets), 1.0)
    }

    func saveToSharedDefaults() {
        let defaults = UserDefaults(suiteName: WatchSyncConstants.appGroupID) ?? .standard
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: WatchSyncConstants.widgetStateKey)
        }
    }

    static func loadFromSharedDefaults() -> WatchWidgetSharedState {
        let defaults = UserDefaults(suiteName: WatchSyncConstants.appGroupID) ?? .standard
        guard let data = defaults.data(forKey: WatchSyncConstants.widgetStateKey),
              let decoded = try? JSONDecoder().decode(WatchWidgetSharedState.self, from: data) else {
            return .placeholder
        }
        return decoded
    }
}
