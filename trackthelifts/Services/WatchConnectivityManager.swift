//
//  WatchConnectivityManager.swift
//  TrackTheLifts
//

import Foundation
import SwiftData
import WatchConnectivity

extension Notification.Name {
    /// Posted on the main actor when Apple Watch mutates an active workout's sets or exercises.
    static let watchDidMutateActiveWorkout = Notification.Name("watchDidMutateActiveWorkout")
    /// Posted on the main actor when Apple Watch finishes or cancels the active workout.
    static let watchDidEndActiveWorkout = Notification.Name("watchDidEndActiveWorkout")
}

// MARK: - Pure Snapshot Builder & Command Processor (Testable)

@MainActor
enum WatchSyncBuilder {
    static func entitlements(
        tier: SubscriptionTier,
        isInFreeTrial: Bool = false
    ) -> WatchEntitlements {
        WatchEntitlements(
            isPro: tier == .pro,
            canUseAccentThemes: SubscriptionAccessPolicy.canAccess(.accentThemes, tier: tier, isInFreeTrial: isInFreeTrial),
            canUseEffortTracking: SubscriptionAccessPolicy.canAccess(.effortTracking, tier: tier, isInFreeTrial: isInFreeTrial),
            canUseSupersets: SubscriptionAccessPolicy.canAccess(.supersets, tier: tier, isInFreeTrial: isInFreeTrial),
            canUseHydrationTracking: SubscriptionAccessPolicy.canAccess(.hydrationTracking, tier: tier, isInFreeTrial: isInFreeTrial),
            canUseSupplementTracking: SubscriptionAccessPolicy.canAccess(.supplementTracking, tier: tier, isInFreeTrial: isInFreeTrial)
        )
    }

    static func buildSnapshot(
        in context: ModelContext,
        entitlements: WatchEntitlements,
        preferences: WatchPreferences,
        activeWorkout: Workout?,
        restTimer: WatchRestTimerState?,
        acknowledgedCommandIDs: [UUID] = [],
        now: Date = .now
    ) -> WatchSyncSnapshot {
        // Routines (non-deleted)
        let templateDescriptor = FetchDescriptor<WorkoutTemplate>(
            predicate: #Predicate { !$0.isDeleted },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        let templates = (try? context.fetch(templateDescriptor)) ?? []
        let routines: [WatchRoutineSummary] = templates.compactMap { template in
            let sortedItems = (template.templateExercises ?? [])
                .filter { !$0.isDeleted }
                .sorted { $0.order < $1.order }
            let mappedExercises: [WatchRoutineExercise] = sortedItems.compactMap { item in
                guard let exercise = item.exercise, !exercise.isDeleted else { return nil }
                return WatchRoutineExercise(
                    id: item.id,
                    exerciseID: exercise.id,
                    exerciseName: exercise.name,
                    order: item.order,
                    targetSets: max(item.targetSets, 1),
                    targetReps: item.targetReps,
                    targetWeight: item.targetWeight,
                    supersetGroupID: entitlements.canUseSupersets ? item.supersetGroupID : nil
                )
            }
            guard !mappedExercises.isEmpty else { return nil }
            return WatchRoutineSummary(
                id: template.id,
                name: template.name.isEmpty ? "Routine" : template.name,
                isStarter: template.isStarterRoutine,
                exercises: mappedExercises
            )
        }

        // Exercises catalog (compact list for quick-adding on Watch)
        let exerciseDescriptor = FetchDescriptor<Exercise>(
            predicate: #Predicate { !$0.isDeleted },
            sortBy: [SortDescriptor(\.name)]
        )
        let allExercises = (try? context.fetch(exerciseDescriptor)) ?? []
        let watchExercises = allExercises.prefix(120).map { exercise in
            WatchExerciseItem(
                id: exercise.id,
                name: exercise.name,
                categoryRaw: exercise.categoryRawValue,
                bodypartName: exercise.bodypart?.name
            )
        }

        // Active workout state
        let watchWorkout = activeWorkout.map { workout in
            buildWorkoutState(
                from: workout,
                in: context,
                unitLabel: preferences.weightUnitLabel,
                supersetsEnabled: entitlements.canUseSupersets
            )
        }

        // Pro Daily snapshot (only populated when user has hydration or supplement access)
        let daily: WatchDailySnapshot?
        if entitlements.hasAnyDailyAccess {
            daily = buildDailySnapshot(
                in: context,
                entitlements: entitlements,
                preferences: preferences,
                now: now
            )
        } else {
            daily = nil
        }

        return WatchSyncSnapshot(
            timestamp: now,
            entitlements: entitlements,
            preferences: preferences,
            routines: routines,
            exercises: watchExercises,
            activeWorkout: watchWorkout,
            restTimer: restTimer,
            daily: daily,
            acknowledgedCommandIDs: acknowledgedCommandIDs.isEmpty ? nil : acknowledgedCommandIDs
        )
    }

    static func buildWorkoutState(
        from workout: Workout,
        in context: ModelContext,
        unitLabel: String,
        supersetsEnabled: Bool
    ) -> WatchWorkoutState {
        let activeSets = (workout.exerciseSets ?? [])
            .filter { !$0.isDeleted }
            .sorted { lhs, rhs in
                if lhs.exerciseOrder != rhs.exerciseOrder {
                    return lhs.exerciseOrder < rhs.exerciseOrder
                }
                return lhs.order < rhs.order
            }

        let mappedSets: [WatchSetSnapshot] = activeSets.map { set in
            let prev = previousSummary(for: set, in: context, unitLabel: unitLabel)
            return WatchSetSnapshot(
                id: set.id,
                exerciseID: set.exercise?.id ?? UUID(),
                exerciseName: set.exerciseName,
                order: set.order,
                exerciseOrder: set.exerciseOrder,
                weight: set.weight,
                reps: set.reps,
                isCompleted: set.isCompleted,
                setTypeRaw: set.classification.rawValue,
                intensityMetricRaw: set.intensityMetricRaw,
                intensityValue: set.intensityValue,
                supersetGroupID: supersetsEnabled ? set.supersetGroupID : nil,
                previousSummary: prev
            )
        }

        let latestUpdatedAt = max(
            workout.updatedAt,
            activeSets.map(\.updatedAt).max() ?? workout.updatedAt
        )

        return WatchWorkoutState(
            id: workout.id,
            title: workout.title.isEmpty ? "Workout" : workout.title,
            startedAt: workout.createdAt,
            updatedAt: latestUpdatedAt,
            sets: mappedSets,
            isMirroredFromPhone: true
        )
    }

    private static func previousSummary(
        for set: ExerciseSet,
        in context: ModelContext,
        unitLabel: String
    ) -> String? {
        guard let exerciseID = set.exercise?.id,
              let workoutID = set.workout?.id else { return nil }
        let order = set.order
        let descriptor = FetchDescriptor<ExerciseSet>(
            predicate: #Predicate<ExerciseSet> { candidate in
                candidate.exercise?.id == exerciseID
                    && candidate.workout?.id != workoutID
                    && candidate.order == order
                    && candidate.workout?.completedAt != nil
                    && candidate.workout?.isDeleted == false
            },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        guard let previous = try? context.fetch(descriptor).first else { return nil }
        return "\(WatchDesign.formatWeight(previous.weight)) \(unitLabel) × \(previous.reps)"
    }

    private static func buildDailySnapshot(
        in context: ModelContext,
        entitlements: WatchEntitlements,
        preferences: WatchPreferences,
        now: Date
    ) -> WatchDailySnapshot {
        let todayKey = DateKey.string(from: now)

        var todayWaterML: Double = 0
        if entitlements.canUseHydrationTracking {
            let waterDescriptor = FetchDescriptor<WaterEntry>(
                predicate: #Predicate { !$0.isDeleted && $0.dayKey == todayKey }
            )
            let entries = (try? context.fetch(waterDescriptor)) ?? []
            todayWaterML = entries.reduce(0) { $0 + $1.amountML }
        }

        var watchSupplements: [WatchSupplementItem] = []
        if entitlements.canUseSupplementTracking {
            let suppDescriptor = FetchDescriptor<Supplement>(
                predicate: #Predicate { !$0.isArchived && !$0.isDeleted },
                sortBy: [SortDescriptor(\.sortOrder)]
            )
            let supplements = (try? context.fetch(suppDescriptor)) ?? []
            watchSupplements = supplements.map { supplement in
                WatchSupplementItem(
                    id: supplement.id,
                    name: supplement.name,
                    dosage: supplement.dosage,
                    timeOfDayRaw: supplement.timeOfDayRaw,
                    iconName: supplement.iconName,
                    colorHex: supplement.colorHex,
                    isTakenToday: supplement.isTaken(on: todayKey)
                )
            }
        }

        return WatchDailySnapshot(
            dayKey: todayKey,
            todayWaterML: todayWaterML,
            dailyWaterGoalML: preferences.dailyWaterGoalML,
            waterUnitRaw: preferences.waterUnitRaw,
            supplements: watchSupplements
        )
    }
}

@MainActor
enum WatchCommandProcessor {
    struct Result: Equatable {
        var didMutateActiveWorkout = false
        var didEndActiveWorkout = false
        var completedWorkoutIDNeedingHealthKitExport: UUID?
    }

    @discardableResult
    static func apply(
        _ command: WatchCommand,
        in context: ModelContext,
        entitlements: WatchEntitlements,
        sessionManager: WorkoutSessionManager = .shared
    ) -> Result {
        var result = Result()

        switch command {
        case .requestSync:
            return result

        case .startWorkout(let watchWorkout):
            // If this workout already exists, leave it alone; otherwise create an active workout
            // so iPhone immediately mirrors the Watch session.
            if fetchWorkout(id: watchWorkout.id, in: context) == nil {
                // Deactivate any stale active workout first to preserve the single-active invariant.
                if let existingActive = sessionManager.getActiveWorkout(from: context),
                   existingActive.id != watchWorkout.id {
                    existingActive.isActive = false
                    existingActive.updatedAt = .now
                }

                let workout = Workout(
                    id: watchWorkout.id,
                    title: watchWorkout.title.isEmpty ? "Watch Workout" : watchWorkout.title,
                    date: watchWorkout.startedAt,
                    isActive: true,
                    createdAt: watchWorkout.startedAt,
                    updatedAt: watchWorkout.updatedAt
                )
                context.insert(workout)
                populateSets(from: watchWorkout.sets, into: workout, in: context, entitlements: entitlements)
                try? context.save()

                sessionManager.startWorkout(workoutID: workout.id)
                sessionManager.minimizeWorkout()
                result.didMutateActiveWorkout = true
            }

        case .updateSet(let workoutID, let update):
            guard let workout = fetchWorkout(id: workoutID, in: context) else { return result }
            if let existingSet = (workout.exerciseSets ?? []).first(where: { $0.id == update.setID }) {
                existingSet.weight = update.weight
                existingSet.reps = update.reps
                existingSet.isCompleted = update.isCompleted
                if let classification = SetClassification(rawValue: update.setTypeRaw) {
                    existingSet.setType = classification
                }
                if entitlements.canUseEffortTracking {
                    existingSet.intensityMetricRaw = update.intensityMetricRaw
                    existingSet.intensityValue = update.intensityValue
                }
                existingSet.updatedAt = .now
                workout.updatedAt = .now
                try? context.save()
                result.didMutateActiveWorkout = true
            } else {
                let exercise = resolveExercise(id: update.exerciseID, name: update.exerciseName, in: context)
                let newSet = ExerciseSet(
                    id: update.setID,
                    weight: update.weight,
                    reps: update.reps,
                    order: update.order,
                    exerciseOrder: update.exerciseOrder,
                    exercise: exercise,
                    workout: workout,
                    isCompleted: update.isCompleted,
                    setType: SetClassification(rawValue: update.setTypeRaw) ?? .working,
                    intensityMetric: entitlements.canUseEffortTracking
                        ? update.intensityMetricRaw.flatMap(IntensityMetric.init(rawValue:))
                        : nil,
                    intensityValue: entitlements.canUseEffortTracking ? update.intensityValue : nil,
                    supersetGroupID: entitlements.canUseSupersets ? update.supersetGroupID : nil
                )
                context.insert(newSet)
                workout.exerciseSets.append(newSet)
                workout.updatedAt = .now
                try? context.save()
                result.didMutateActiveWorkout = true
            }

        case .addSet(let workoutID, let snapshot), .addExercise(let workoutID, let snapshot):
            guard let workout = fetchWorkout(id: workoutID, in: context) else { return result }
            guard !(workout.exerciseSets ?? []).contains(where: { $0.id == snapshot.id }) else {
                return result
            }
            let exercise = resolveExercise(id: snapshot.exerciseID, name: snapshot.exerciseName, in: context)
            let newSet = ExerciseSet(
                id: snapshot.id,
                weight: snapshot.weight,
                reps: snapshot.reps,
                order: snapshot.order,
                exerciseOrder: snapshot.exerciseOrder,
                exercise: exercise,
                workout: workout,
                isCompleted: snapshot.isCompleted,
                setType: SetClassification(rawValue: snapshot.setTypeRaw) ?? .working,
                intensityMetric: entitlements.canUseEffortTracking
                    ? snapshot.intensityMetricRaw.flatMap(IntensityMetric.init(rawValue:))
                    : nil,
                intensityValue: entitlements.canUseEffortTracking ? snapshot.intensityValue : nil,
                supersetGroupID: entitlements.canUseSupersets ? snapshot.supersetGroupID : nil
            )
            context.insert(newSet)
            workout.exerciseSets.append(newSet)
            workout.updatedAt = .now
            try? context.save()
            result.didMutateActiveWorkout = true

        case .deleteSet(let workoutID, let setID):
            guard let workout = fetchWorkout(id: workoutID, in: context),
                  let target = (workout.exerciseSets ?? []).first(where: { $0.id == setID }) else {
                return result
            }
            let exerciseID = target.exercise?.id
            let exerciseName = target.exerciseName
            workout.preserveExerciseNote(beforeDeleting: target)
            workout.exerciseSets.removeAll { $0.id == setID }
            context.delete(target)

            let remaining = (workout.exerciseSets ?? [])
                .filter { !$0.isDeleted && ($0.exercise?.id == exerciseID || $0.exerciseName == exerciseName) }
                .sorted { $0.order < $1.order }
            for (index, remainingSet) in remaining.enumerated() {
                remainingSet.order = index
                remainingSet.updatedAt = .now
            }
            workout.normalizeSupersets()
            workout.updatedAt = .now
            try? context.save()
            result.didMutateActiveWorkout = true

        case .finishWorkout(let watchWorkout, let completedAt, let healthKitUUID):
            let workout: Workout
            if let existing = fetchWorkout(id: watchWorkout.id, in: context) {
                workout = existing
                syncSets(from: watchWorkout.sets, into: workout, in: context, entitlements: entitlements)
            } else {
                workout = Workout(
                    id: watchWorkout.id,
                    title: watchWorkout.title.isEmpty ? "Watch Workout" : watchWorkout.title,
                    date: watchWorkout.startedAt,
                    isActive: false,
                    completedAt: completedAt,
                    createdAt: watchWorkout.startedAt,
                    updatedAt: completedAt,
                    healthKitWorkoutUUID: healthKitUUID
                )
                context.insert(workout)
                populateSets(from: watchWorkout.sets, into: workout, in: context, entitlements: entitlements)
            }

            workout.title = watchWorkout.title.isEmpty ? workout.title : watchWorkout.title
            workout.isActive = false
            workout.completedAt = completedAt
            workout.updatedAt = completedAt
            if let healthKitUUID {
                workout.healthKitWorkoutUUID = healthKitUUID
            }

            try? context.save()

            if sessionManager.activeWorkoutID == workout.id {
                sessionManager.completeWorkout()
            }
            result.didEndActiveWorkout = true
            if workout.healthKitWorkoutUUID == nil {
                result.completedWorkoutIDNeedingHealthKitExport = workout.id
            }

        case .cancelWorkout(let workoutID):
            if let existing = fetchWorkout(id: workoutID, in: context), existing.isActive {
                context.delete(existing)
                try? context.save()
            }
            if sessionManager.activeWorkoutID == workoutID {
                sessionManager.completeWorkout()
            }
            result.didEndActiveWorkout = true

        case .startRestTimer, .adjustRestTimer, .cancelRestTimer:
            break

        case .logWater(let entryID, let amountML, let date):
            guard entitlements.canUseHydrationTracking, amountML > 0 else { return result }
            let existingDescriptor = FetchDescriptor<WaterEntry>(
                predicate: #Predicate { $0.id == entryID }
            )
            if ((try? context.fetch(existingDescriptor)) ?? []).isEmpty {
                let entry = WaterEntry(
                    id: entryID,
                    date: date,
                    amountML: amountML,
                    label: "Apple Watch"
                )
                context.insert(entry)
                try? context.save()
            }

        case .removeWater(let amountML, let date):
            guard entitlements.canUseHydrationTracking, amountML > 0 else { return result }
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

        case .toggleSupplement(let supplementID, let date, let isTaken):
            guard entitlements.canUseSupplementTracking else { return result }
            let descriptor = FetchDescriptor<Supplement>(
                predicate: #Predicate { $0.id == supplementID && !$0.isDeleted }
            )
            guard let supplement = try? context.fetch(descriptor).first else { return result }
            let dayKey = DateKey.string(from: date)
            let matchingLogs = (supplement.logs ?? []).filter { $0.dayKey == dayKey && !$0.isDeleted }

            if isTaken, matchingLogs.isEmpty {
                let log = SupplementLog(date: date, takenAt: date, supplement: supplement)
                context.insert(log)
                if !(supplement.logs ?? []).contains(where: { $0.id == log.id }) {
                    supplement.logs.append(log)
                }
                supplement.updatedAt = .now
                try? context.save()
            } else if !isTaken, !matchingLogs.isEmpty {
                for existingLog in matchingLogs {
                    context.delete(existingLog)
                }
                supplement.logs.removeAll { $0.dayKey == dayKey }
                supplement.updatedAt = .now
                try? context.save()
            }
        }

        return result
    }

    private static func fetchWorkout(id: UUID, in context: ModelContext) -> Workout? {
        let descriptor = FetchDescriptor<Workout>(
            predicate: #Predicate { $0.id == id && !$0.isDeleted }
        )
        return try? context.fetch(descriptor).first
    }

    private static func resolveExercise(id: UUID, name: String, in context: ModelContext) -> Exercise {
        let byID = FetchDescriptor<Exercise>(
            predicate: #Predicate { $0.id == id && !$0.isDeleted }
        )
        if let found = try? context.fetch(byID).first {
            return found
        }

        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let allDescriptor = FetchDescriptor<Exercise>(
            predicate: #Predicate { !$0.isDeleted }
        )
        if let byName = (try? context.fetch(allDescriptor))?.first(where: {
            $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            return byName
        }

        let created = Exercise(id: id, name: trimmed.isEmpty ? "Exercise" : trimmed)
        context.insert(created)
        return created
    }

    private static func populateSets(
        from snapshots: [WatchSetSnapshot],
        into workout: Workout,
        in context: ModelContext,
        entitlements: WatchEntitlements
    ) {
        for snap in snapshots {
            let exercise = resolveExercise(id: snap.exerciseID, name: snap.exerciseName, in: context)
            let set = ExerciseSet(
                id: snap.id,
                weight: snap.weight,
                reps: snap.reps,
                order: snap.order,
                exerciseOrder: snap.exerciseOrder,
                exercise: exercise,
                workout: workout,
                isCompleted: snap.isCompleted,
                setType: SetClassification(rawValue: snap.setTypeRaw) ?? .working,
                intensityMetric: entitlements.canUseEffortTracking
                    ? snap.intensityMetricRaw.flatMap(IntensityMetric.init(rawValue:))
                    : nil,
                intensityValue: entitlements.canUseEffortTracking ? snap.intensityValue : nil,
                supersetGroupID: entitlements.canUseSupersets ? snap.supersetGroupID : nil
            )
            context.insert(set)
            workout.exerciseSets.append(set)
        }
    }

    private static func syncSets(
        from snapshots: [WatchSetSnapshot],
        into workout: Workout,
        in context: ModelContext,
        entitlements: WatchEntitlements
    ) {
        let existingByID = Dictionary(
            uniqueKeysWithValues: (workout.exerciseSets ?? []).map { ($0.id, $0) }
        )
        for snap in snapshots {
            if let existing = existingByID[snap.id] {
                existing.weight = snap.weight
                existing.reps = snap.reps
                existing.order = snap.order
                existing.exerciseOrder = snap.exerciseOrder
                existing.isCompleted = snap.isCompleted
                existing.setType = SetClassification(rawValue: snap.setTypeRaw) ?? .working
                if entitlements.canUseEffortTracking {
                    existing.intensityMetricRaw = snap.intensityMetricRaw
                    existing.intensityValue = snap.intensityValue
                }
                existing.updatedAt = .now
            } else {
                let exercise = resolveExercise(id: snap.exerciseID, name: snap.exerciseName, in: context)
                let created = ExerciseSet(
                    id: snap.id,
                    weight: snap.weight,
                    reps: snap.reps,
                    order: snap.order,
                    exerciseOrder: snap.exerciseOrder,
                    exercise: exercise,
                    workout: workout,
                    isCompleted: snap.isCompleted,
                    setType: SetClassification(rawValue: snap.setTypeRaw) ?? .working,
                    intensityMetric: entitlements.canUseEffortTracking
                        ? snap.intensityMetricRaw.flatMap(IntensityMetric.init(rawValue:))
                        : nil,
                    intensityValue: entitlements.canUseEffortTracking ? snap.intensityValue : nil,
                    supersetGroupID: entitlements.canUseSupersets ? snap.supersetGroupID : nil
                )
                context.insert(created)
                workout.exerciseSets.append(created)
            }
        }
    }
}

// MARK: - Watch Companion Status & Discovery Policy

enum WatchCompanionDiscoveryPolicy {
    /// Shows the one-time Watch discovery card only when the user actually has a paired Apple
    /// Watch, has not installed the ForgeLyte Lift Watch app yet, hasn't dismissed the card,
    /// and no higher-priority onboarding/update/iCloud card is currently visible.
    static func shouldShowInstallBanner(
        hasCompletedOnboarding: Bool,
        showsWhatsNew: Bool,
        showsCloudSyncAnnouncement: Bool,
        isPaired: Bool,
        isWatchAppInstalled: Bool,
        hasSeenAnnouncement: Bool
    ) -> Bool {
        hasCompletedOnboarding
            && !showsWhatsNew
            && !showsCloudSyncAnnouncement
            && isPaired
            && !isWatchAppInstalled
            && !hasSeenAnnouncement
    }
}

@Observable
@MainActor
final class WatchCompanionStatus {
    static let shared = WatchCompanionStatus()

    @ObservationIgnored
    private let userDefaults: UserDefaults
    @ObservationIgnored
    private let seenAnnouncementKey = "hasSeenWatchCompanionAnnouncement"

    var isSupported: Bool = WCSession.isSupported()
    var isPaired: Bool = false
    var isWatchAppInstalled: Bool = false
    var isReachable: Bool = false
    var lastSyncDate: Date?

    var hasSeenAnnouncement: Bool {
        didSet { userDefaults.set(hasSeenAnnouncement, forKey: seenAnnouncementKey) }
    }

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.hasSeenAnnouncement = userDefaults.bool(forKey: seenAnnouncementKey)
    }

    func update(from session: WCSession) {
        isSupported = WCSession.isSupported()
        guard session.activationState == .activated else { return }
        isPaired = session.isPaired
        isWatchAppInstalled = session.isWatchAppInstalled
        isReachable = session.isReachable
    }
}

// MARK: - iPhone WCSession Manager

@MainActor
final class WatchConnectivityManager: NSObject {
    static let shared = WatchConnectivityManager()

    private var modelContainer: ModelContainer?
    private var session: WCSession?
    private var pendingSyncTask: Task<Void, Never>?
    private let processedEnvelopeKey = "watchProcessedEnvelopeIDs"
    private var processedEnvelopeIDs: [String] = []

    private override init() {
        super.init()
        processedEnvelopeIDs = UserDefaults.standard.stringArray(forKey: processedEnvelopeKey) ?? []
    }

    func configure(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        guard WCSession.isSupported() else { return }

        let wcSession = WCSession.default
        wcSession.delegate = self
        wcSession.activate()
        self.session = wcSession
    }

    /// Schedules a coalesced snapshot push to the paired Apple Watch.
    func syncToWatch(immediate: Bool = false) {
        guard WCSession.isSupported() else { return }
        pendingSyncTask?.cancel()

        if immediate {
            pushCurrentSnapshot()
            return
        }

        pendingSyncTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self?.pushCurrentSnapshot()
        }
    }

    private func pushCurrentSnapshot() {
        guard let session,
              session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled,
              let modelContainer else { return }

        let context = modelContainer.mainContext
        let revenueCat = RevenueCatService.shared

        let entitlements = WatchEntitlements(
            isPro: revenueCat.currentTier == .pro,
            canUseAccentThemes: revenueCat.canAccess(.accentThemes),
            canUseEffortTracking: revenueCat.canAccess(.effortTracking),
            canUseSupersets: revenueCat.canAccess(.supersets),
            canUseHydrationTracking: revenueCat.canAccess(.hydrationTracking),
            canUseSupplementTracking: revenueCat.canAccess(.supplementTracking)
        )

        let dailyPrefs = DailyTrackerPreferences.shared
        let preferences = WatchPreferences(
            accentThemeRaw: ThemePreference.shared.theme.rawValue,
            weightUnitRaw: WeightUnitPreference.shared.unit.rawValue,
            restTimerDurationSeconds: RestTimerDurationPreference.shared.duration,
            intensityModeRaw: IntensityAccessPolicy.effectiveMode(
                selectedMode: IntensityPreference.shared.mode,
                hasProAccess: entitlements.canUseEffortTracking
            ).rawValue,
            timerHapticsEnabled: TimerSoundPreference.shared.isEnabled,
            waterUnitRaw: dailyPrefs.waterUnit.rawValue,
            dailyWaterGoalML: dailyPrefs.dailyWaterGoalML
        )

        let activeWorkout = WorkoutSessionManager.shared.getActiveWorkout(from: context)
        let restTimer: WatchRestTimerState?
        if RestTimerManager.shared.isRunning, let endDate = RestTimerManager.shared.endDate {
            restTimer = WatchRestTimerState(
                endDate: endDate,
                exerciseName: RestTimerManager.shared.activeExerciseName ?? "Rest",
                totalDuration: RestTimerDurationPreference.shared.duration
            )
        } else {
            restTimer = nil
        }

        let recentAckIDs = processedEnvelopeIDs.suffix(40).compactMap(UUID.init(uuidString:))

        let snapshot = WatchSyncBuilder.buildSnapshot(
            in: context,
            entitlements: entitlements,
            preferences: preferences,
            activeWorkout: activeWorkout,
            restTimer: restTimer,
            acknowledgedCommandIDs: recentAckIDs
        )

        guard let payload = snapshot.encodedDictionary() else { return }

        // Always persist latest state via applicationContext so Watch gets it on next wake.
        do {
            try session.updateApplicationContext(payload)
            WatchCompanionStatus.shared.lastSyncDate = .now
        } catch {
            print("Failed to update Watch applicationContext: \(error)")
        }

        // Also deliver immediately when Watch is actively reachable in the gym.
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { error in
                print("Watch sendMessage failed (context still updated): \(error)")
            }
        }
    }

    private func handleIncomingDictionary(_ dictionary: [String: Any]) {
        guard let envelope = WatchCommandEnvelope.decode(from: dictionary) else { return }
        let idString = envelope.id.uuidString

        // Allow repeated `.requestSync` commands, deduplicate all mutating commands.
        if case .requestSync = envelope.command {
            pushCurrentSnapshot()
            return
        }

        guard !processedEnvelopeIDs.contains(idString) else { return }
        rememberProcessedEnvelopeID(idString)

        // Handle rest timer commands first (they don't require SwiftData)
        switch envelope.command {
        case .startRestTimer(let endDate, let exerciseName, _):
            RestTimerManager.shared.syncFromWatchStart(endDate: endDate, exerciseName: exerciseName)
            pushCurrentSnapshot()
            return
        case .adjustRestTimer(let endDate):
            RestTimerManager.shared.syncFromWatchAdjust(endDate: endDate)
            pushCurrentSnapshot()
            return
        case .cancelRestTimer:
            RestTimerManager.shared.syncFromWatchCancel()
            pushCurrentSnapshot()
            return
        default:
            break
        }

        guard let modelContainer else { return }
        let context = modelContainer.mainContext
        let revenueCat = RevenueCatService.shared

        let entitlements = WatchEntitlements(
            isPro: revenueCat.currentTier == .pro,
            canUseAccentThemes: revenueCat.canAccess(.accentThemes),
            canUseEffortTracking: revenueCat.canAccess(.effortTracking),
            canUseSupersets: revenueCat.canAccess(.supersets),
            canUseHydrationTracking: revenueCat.canAccess(.hydrationTracking),
            canUseSupplementTracking: revenueCat.canAccess(.supplementTracking)
        )

        let outcome = WatchCommandProcessor.apply(
            envelope.command,
            in: context,
            entitlements: entitlements
        )

        if outcome.didMutateActiveWorkout {
            NotificationCenter.default.post(name: .watchDidMutateActiveWorkout, object: nil)
        }

        if outcome.didEndActiveWorkout {
            RestTimerManager.shared.syncFromWatchCancel()
            NotificationCenter.default.post(name: .watchDidEndActiveWorkout, object: nil)
        }

        if let workoutID = outcome.completedWorkoutIDNeedingHealthKitExport {
            let descriptor = FetchDescriptor<Workout>(
                predicate: #Predicate { $0.id == workoutID }
            )
            if let workout = try? context.fetch(descriptor).first {
                Task {
                    await HealthKitWorkoutService.shared.saveCompletedWorkout(workout)
                    try? context.save()
                }
            }
        }

        switch envelope.command {
        case .logWater, .removeWater, .toggleSupplement:
            // Coalesce rapid Watch Daily taps slightly before echoing snapshot back.
            syncToWatch()
        default:
            pushCurrentSnapshot()
        }
    }

    private func rememberProcessedEnvelopeID(_ id: String) {
        processedEnvelopeIDs.append(id)
        if processedEnvelopeIDs.count > 200 {
            processedEnvelopeIDs.removeFirst(processedEnvelopeIDs.count - 200)
        }
        UserDefaults.standard.set(processedEnvelopeIDs, forKey: processedEnvelopeKey)
    }
}

// MARK: - WCSessionDelegate

extension WatchConnectivityManager: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if let error {
            print("WCSession activation error: \(error)")
        }
        Task { @MainActor in
            WatchCompanionStatus.shared.update(from: session)
            if activationState == .activated {
                self.pushCurrentSnapshot()
            }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            WatchCompanionStatus.shared.update(from: session)
            if session.isReachable {
                self.pushCurrentSnapshot()
            }
        }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            WatchCompanionStatus.shared.update(from: session)
            self.pushCurrentSnapshot()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            self.handleIncomingDictionary(message)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        Task { @MainActor in
            self.handleIncomingDictionary(message)
            replyHandler(["ack": true])
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in
            self.handleIncomingDictionary(userInfo)
        }
    }
}
