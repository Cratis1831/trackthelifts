//
//  WatchStore.swift
//  TrackTheLiftsWatch
//

import Foundation
import SwiftUI
import WatchConnectivity
import WatchKit
import WidgetKit

struct WatchCompletionSummary: Equatable, Identifiable {
    let id = UUID()
    let title: String
    let duration: TimeInterval
    let completedSets: Int
    let totalVolume: Double
    let unitLabel: String
    let averageHeartRate: Double?
    let activeCalories: Double
}

/// Single source of truth for the watchOS app.
/// Manages WatchConnectivity sync with iPhone, active workout state (both mirrored and
/// standalone), automatic rest timer with haptics, Pro Daily quick-actions, and Widget state.
@Observable
@MainActor
final class WatchStore: NSObject {
    static let shared = WatchStore()

    // MARK: - Synced State from iPhone

    private(set) var entitlements: WatchEntitlements = .free
    private(set) var preferences: WatchPreferences = .default
    private(set) var routines: [WatchRoutineSummary] = []
    private(set) var exercises: [WatchExerciseItem] = WatchStore.fallbackExercises
    private(set) var daily: WatchDailySnapshot?
    private(set) var isPhoneReachable = false

    // MARK: - Active Workout & Rest Timer

    private(set) var activeWorkout: WatchWorkoutState?
    var selectedSetID: UUID?
    private(set) var restTimer: WatchRestTimerState?
    var isRestTimerOverlayPresented = false
    var completionSummary: WatchCompletionSummary?
    var hydrationGoalCelebration: WatchHydrationCelebration?
    var requestedTab: WatchHomeTab = .lift

    enum WatchHomeTab: Hashable {
        case lift
        case daily
    }

    // MARK: - Private Storage

    @ObservationIgnored
    private let snapshotStorageKey = "watchCachedSnapshotData"
    @ObservationIgnored
    private let localWorkoutStorageKey = "watchActiveWorkoutData"
    @ObservationIgnored
    private var session: WCSession?
    @ObservationIgnored
    private var restTimerCompletionTask: Task<Void, Never>?
    @ObservationIgnored
    private var phoneDailyBaseline: WatchDailySnapshot?
    @ObservationIgnored
    private var pendingDailyMutations: [WatchPendingDailyMutation] = []

    private override init() {
        super.init()
        loadCachedState()
        #if DEBUG
        if !applyScreenshotScenarioIfNeeded() {
            activateConnectivity()
        }
        #else
        activateConnectivity()
        #endif
        publishWidgetState()
    }

    // MARK: - Computed Theme & Access Helpers

    var effectiveAccentThemeRaw: String {
        preferences.effectiveAccentThemeRaw(entitlements: entitlements)
    }

    var accentColor: Color {
        WatchDesign.accentColor(for: effectiveAccentThemeRaw)
    }

    var onAccentColor: Color {
        WatchDesign.contrastingForeground(for: effectiveAccentThemeRaw)
    }

    var effectiveIntensityModeRaw: String {
        preferences.effectiveIntensityModeRaw(entitlements: entitlements)
    }

    var selectedSet: WatchSetSnapshot? {
        guard let workout = activeWorkout else { return nil }
        if let selectedSetID, let match = workout.sets.first(where: { $0.id == selectedSetID }) {
            return match
        }
        return workout.firstIncompleteSetID().flatMap { id in
            workout.sets.first(where: { $0.id == id })
        } ?? workout.sets.first
    }

    var currentExerciseGroup: WatchWorkoutState.ExerciseGroup? {
        guard let workout = activeWorkout else { return nil }
        if let current = selectedSet {
            return workout.exerciseGroups.first(where: { $0.exerciseName == current.exerciseName })
        }
        return workout.exerciseGroups.first
    }

    // MARK: - Connectivity

    private func activateConnectivity() {
        guard WCSession.isSupported() else { return }
        let wc = WCSession.default
        wc.delegate = self
        wc.activate()
        self.session = wc
    }

    func requestSyncFromPhone() {
        sendCommand(.requestSync, durable: false)
    }

    @discardableResult
    private func sendCommand(_ command: WatchCommand, durable: Bool = true) -> UUID {
        let envelope = WatchCommandEnvelope(command: command)
        guard let session, session.activationState == .activated else { return envelope.id }
        guard let payload = envelope.encodedDictionary() else { return envelope.id }

        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil) { [weak self] _ in
                if durable {
                    self?.session?.transferUserInfo(payload)
                }
            }
        } else if durable {
            session.transferUserInfo(payload)
        }
        return envelope.id
    }

    // MARK: - Workout Lifecycle

    func startRoutine(_ routine: WatchRoutineSummary) {
        let workout = WatchWorkoutState.fromRoutine(
            routine,
            supersetsEnabled: entitlements.canUseSupersets
        )
        activeWorkout = workout
        selectedSetID = workout.firstIncompleteSetID()
        completionSummary = nil
        persistLocalWorkout()
        publishWidgetState()
        playHaptic(.start)

        sendCommand(.startWorkout(workout: workout))
        Task {
            await WatchWorkoutHealthManager.shared.startSessionIfAuthorized(
                workoutID: workout.id,
                title: workout.title,
                startDate: workout.startedAt
            )
        }
    }

    func startEmptyWorkout(title: String = "Quick Workout") {
        let now = Date()
        let workout = WatchWorkoutState(
            id: UUID(),
            title: title,
            startedAt: now,
            updatedAt: now,
            sets: [],
            isMirroredFromPhone: false
        )
        activeWorkout = workout
        selectedSetID = nil
        completionSummary = nil
        persistLocalWorkout()
        publishWidgetState()
        playHaptic(.start)

        sendCommand(.startWorkout(workout: workout))
        Task {
            await WatchWorkoutHealthManager.shared.startSessionIfAuthorized(
                workoutID: workout.id,
                title: workout.title,
                startDate: workout.startedAt
            )
        }
    }

    func addExercise(_ exercise: WatchExerciseItem) {
        guard var workout = activeWorkout else { return }

        let nextExerciseOrder = (workout.sets.map(\.exerciseOrder).max() ?? -1) + 1
        let defaultReps = 10
        let defaultWeight: Double = preferences.isKilograms ? 20 : 45

        let firstSet = WatchSetSnapshot(
            id: UUID(),
            exerciseID: exercise.id,
            exerciseName: exercise.name,
            order: 0,
            exerciseOrder: nextExerciseOrder,
            weight: defaultWeight,
            reps: defaultReps,
            isCompleted: false,
            setTypeRaw: "working",
            intensityMetricRaw: nil,
            intensityValue: nil,
            supersetGroupID: nil,
            previousSummary: nil
        )

        workout.sets.append(firstSet)
        workout.updatedAt = .now
        activeWorkout = workout
        selectedSetID = firstSet.id
        persistLocalWorkout()
        publishWidgetState()
        playHaptic(.click)

        sendCommand(.addExercise(workoutID: workout.id, set: firstSet))
    }

    func addSetToCurrentExercise() {
        guard var workout = activeWorkout,
              let group = currentExerciseGroup,
              let lastSet = group.sets.last else { return }

        let newSet = WatchSetSnapshot(
            id: UUID(),
            exerciseID: lastSet.exerciseID,
            exerciseName: lastSet.exerciseName,
            order: lastSet.order + 1,
            exerciseOrder: lastSet.exerciseOrder,
            weight: lastSet.weight,
            reps: lastSet.reps,
            isCompleted: false,
            setTypeRaw: "working",
            intensityMetricRaw: nil,
            intensityValue: nil,
            supersetGroupID: entitlements.canUseSupersets ? lastSet.supersetGroupID : nil,
            previousSummary: nil
        )

        workout.sets.append(newSet)
        workout.updatedAt = .now
        activeWorkout = workout
        selectedSetID = newSet.id
        persistLocalWorkout()
        publishWidgetState()
        playHaptic(.click)

        sendCommand(.addSet(workoutID: workout.id, set: newSet))
    }

    func selectExerciseGroup(_ group: WatchWorkoutState.ExerciseGroup) {
        if let nextIncomplete = group.sets.first(where: { !$0.isCompleted }) {
            selectedSetID = nextIncomplete.id
        } else {
            selectedSetID = group.sets.last?.id
        }
        publishWidgetState()
        playHaptic(.click)
    }

    func selectSet(id: UUID) {
        guard activeWorkout?.sets.contains(where: { $0.id == id }) == true else { return }
        selectedSetID = id
        publishWidgetState()
        playHaptic(.click)
    }

    func deleteSet(id: UUID) {
        guard var workout = activeWorkout,
              let targetIndex = workout.sets.firstIndex(where: { $0.id == id }) else { return }

        let removed = workout.sets.remove(at: targetIndex)

        // Renumber remaining sets of the same exercise sequentially (0, 1, 2, ...)
        let sameExerciseIndices = workout.sets.indices
            .filter { workout.sets[$0].exerciseName == removed.exerciseName }
            .sorted { workout.sets[$0].order < workout.sets[$1].order }
        for (newOrder, idx) in sameExerciseIndices.enumerated() {
            workout.sets[idx].order = newOrder
        }

        // Normalize supersets if an entire exercise was removed
        if sameExerciseIndices.isEmpty, let ssID = removed.supersetGroupID {
            for idx in workout.sets.indices where workout.sets[idx].supersetGroupID == ssID {
                workout.sets[idx].supersetGroupID = nil
            }
        }

        workout.updatedAt = .now
        activeWorkout = workout

        if selectedSetID == id {
            let remainingSame = workout.sets
                .filter { $0.exerciseName == removed.exerciseName }
                .sorted { $0.order < $1.order }
            if let sameOrderMatch = remainingSame.first(where: { $0.order >= removed.order }) ?? remainingSame.last {
                selectedSetID = sameOrderMatch.id
            } else {
                selectedSetID = workout.firstIncompleteSetID()
            }
        }

        persistLocalWorkout()
        publishWidgetState()
        playHaptic(.click)
        sendCommand(.deleteSet(workoutID: workout.id, setID: id))
    }

    func setSetType(for setID: UUID, rawType: String) {
        mutateSet(id: setID) { set in
            set.setTypeRaw = rawType
        }
        playHaptic(.click)
    }

    // MARK: - Fast Mid-Set Mutations

    func updateWeight(for setID: UUID, weight: Double) {
        mutateSet(id: setID) { set in
            set.weight = max(0, (weight * 10).rounded() / 10)
        }
    }

    func adjustWeight(for setID: UUID, delta: Double) {
        guard let current = activeWorkout?.sets.first(where: { $0.id == setID }) else { return }
        updateWeight(for: setID, weight: current.weight + delta)
    }

    func updateReps(for setID: UUID, reps: Int) {
        mutateSet(id: setID) { set in
            set.reps = max(0, min(reps, 999))
        }
    }

    func adjustReps(for setID: UUID, delta: Int) {
        guard let current = activeWorkout?.sets.first(where: { $0.id == setID }) else { return }
        updateReps(for: setID, reps: current.reps + delta)
    }

    func cycleSetType(for setID: UUID) {
        mutateSet(id: setID) { set in
            switch set.setTypeRaw {
            case "working": set.setTypeRaw = "warmup"
            case "warmup": set.setTypeRaw = "failure"
            default: set.setTypeRaw = "working"
            }
        }
        playHaptic(.click)
    }

    func setIntensity(for setID: UUID, metricRaw: String?, value: Double?) {
        guard entitlements.canUseEffortTracking else { return }
        mutateSet(id: setID) { set in
            set.intensityMetricRaw = value == nil ? nil : metricRaw
            set.intensityValue = value
        }
        playHaptic(.click)
    }

    func toggleCompleteSet(_ setID: UUID) {
        guard var workout = activeWorkout,
              let index = workout.sets.firstIndex(where: { $0.id == setID }) else { return }

        var set = workout.sets[index]
        let becomingCompleted = !set.isCompleted

        // If the user hits Complete Set with 0 reps on a quick workout, default to 1 rep
        // rather than blocking them mid-set — or require >= 1 rep if reps > 0 already.
        if becomingCompleted && set.reps == 0 {
            set.reps = 1
        }

        set.isCompleted = becomingCompleted
        workout.sets[index] = set
        workout.updatedAt = .now
        activeWorkout = workout
        persistLocalWorkout()

        let update = WatchSetUpdate(
            setID: set.id,
            exerciseID: set.exerciseID,
            exerciseName: set.exerciseName,
            order: set.order,
            exerciseOrder: set.exerciseOrder,
            weight: set.weight,
            reps: set.reps,
            isCompleted: set.isCompleted,
            setTypeRaw: set.setTypeRaw,
            intensityMetricRaw: set.intensityMetricRaw,
            intensityValue: set.intensityValue,
            supersetGroupID: set.supersetGroupID
        )
        sendCommand(.updateSet(workoutID: workout.id, update: update))

        if becomingCompleted {
            playHaptic(.success)
            startRestTimer(exerciseName: set.exerciseName)
            if let nextID = workout.nextSetID(
                after: set.id,
                supersetsEnabled: entitlements.canUseSupersets
            ) {
                selectedSetID = nextID
            }
        } else {
            playHaptic(.click)
        }

        publishWidgetState()
    }

    private func mutateSet(id: UUID, _ transform: (inout WatchSetSnapshot) -> Void) {
        guard var workout = activeWorkout,
              let index = workout.sets.firstIndex(where: { $0.id == id }) else { return }

        var set = workout.sets[index]
        transform(&set)
        workout.sets[index] = set
        workout.updatedAt = .now
        activeWorkout = workout
        persistLocalWorkout()

        let update = WatchSetUpdate(
            setID: set.id,
            exerciseID: set.exerciseID,
            exerciseName: set.exerciseName,
            order: set.order,
            exerciseOrder: set.exerciseOrder,
            weight: set.weight,
            reps: set.reps,
            isCompleted: set.isCompleted,
            setTypeRaw: set.setTypeRaw,
            intensityMetricRaw: set.intensityMetricRaw,
            intensityValue: set.intensityValue,
            supersetGroupID: set.supersetGroupID
        )
        sendCommand(.updateSet(workoutID: workout.id, update: update))
    }

    func finishWorkout() async {
        guard let workout = activeWorkout else { return }
        let completedAt = Date()
        let healthSummary = await WatchWorkoutHealthManager.shared.finishSession(endDate: completedAt)

        cancelRestTimer(syncToPhone: false)

        let summary = WatchCompletionSummary(
            title: workout.title,
            duration: max(1, completedAt.timeIntervalSince(workout.startedAt)),
            completedSets: workout.completedSetCount,
            totalVolume: workout.totalVolume,
            unitLabel: preferences.weightUnitLabel,
            averageHeartRate: healthSummary.averageHeartRate,
            activeCalories: healthSummary.activeCalories
        )

        activeWorkout = nil
        selectedSetID = nil
        completionSummary = summary
        persistLocalWorkout()
        publishWidgetState()
        playHaptic(.success)

        sendCommand(.finishWorkout(
            workout: workout,
            completedAt: completedAt,
            healthKitWorkoutUUID: healthSummary.healthKitWorkoutUUID
        ))
    }

    func cancelWorkout() {
        guard let workout = activeWorkout else { return }
        WatchWorkoutHealthManager.shared.discardSession()
        cancelRestTimer(syncToPhone: false)
        activeWorkout = nil
        selectedSetID = nil
        persistLocalWorkout()
        publishWidgetState()
        playHaptic(.stop)

        sendCommand(.cancelWorkout(workoutID: workout.id))
    }

    func dismissCompletionSummary() {
        completionSummary = nil
    }

    // MARK: - Rest Timer

    func startRestTimer(duration: TimeInterval? = nil, exerciseName: String) {
        let total = max(10, duration ?? preferences.restTimerDurationSeconds)
        let now = Date()
        let endDate = now.addingTimeInterval(total)
        restTimer = WatchRestTimerState(
            endDate: endDate,
            exerciseName: exerciseName,
            totalDuration: total
        )
        isRestTimerOverlayPresented = true
        scheduleRestTimerCompletionHaptic(for: endDate)
        publishWidgetState()
        sendCommand(.startRestTimer(endDate: endDate, exerciseName: exerciseName, duration: total))
    }

    func adjustRestTimer(deltaSeconds: TimeInterval) {
        guard var timer = restTimer else { return }
        let newEnd = max(Date().addingTimeInterval(5), timer.endDate.addingTimeInterval(deltaSeconds))
        timer.endDate = newEnd
        if deltaSeconds > 0 {
            timer.totalDuration = max(timer.totalDuration, newEnd.timeIntervalSinceNow)
        }
        restTimer = timer
        scheduleRestTimerCompletionHaptic(for: newEnd)
        publishWidgetState()
        playHaptic(.click)
        sendCommand(.adjustRestTimer(endDate: newEnd))
    }

    func cancelRestTimer(syncToPhone: Bool = true) {
        restTimerCompletionTask?.cancel()
        restTimerCompletionTask = nil
        restTimer = nil
        isRestTimerOverlayPresented = false
        publishWidgetState()
        if syncToPhone {
            playHaptic(.click)
            sendCommand(.cancelRestTimer)
        }
    }

    private func scheduleRestTimerCompletionHaptic(for endDate: Date) {
        restTimerCompletionTask?.cancel()
        let remaining = endDate.timeIntervalSinceNow
        guard remaining > 0 else {
            restTimer = nil
            isRestTimerOverlayPresented = false
            return
        }

        restTimerCompletionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, let self else { return }
            if self.preferences.timerHapticsEnabled {
                self.playHaptic(.notification)
            }
            self.restTimer = nil
            self.isRestTimerOverlayPresented = false
            self.publishWidgetState()
        }
    }

    // MARK: - Pro Daily Quick-Actions

    func logWater(amountML: Double) {
        guard entitlements.canUseHydrationTracking, amountML > 0 else { return }
        let now = Date()
        let entryID = UUID()
        let previousML = daily?.todayWaterML ?? 0
        let goalML = daily?.dailyWaterGoalML ?? preferences.dailyWaterGoalML
        let wasComplete = goalML > 0 && previousML >= goalML

        let envelopeID = sendCommand(.logWater(entryID: entryID, amountML: amountML, date: now))

        pendingDailyMutations.append(WatchPendingDailyMutation(
            envelopeID: envelopeID,
            kind: .addWater(amountML),
            sentAt: now
        ))
        refreshResolvedDaily(now: now)
        publishWidgetState()
        playHaptic(.success)

        if let updated = daily, goalML > 0, !wasComplete, updated.todayWaterML >= goalML {
            hydrationGoalCelebration = WatchHydrationCelebration(
                totalFormatted: updated.formattedWater(updated.todayWaterML),
                goalFormatted: updated.formattedWater(goalML)
            )
        }
    }

    func dismissHydrationGoalCelebration() {
        hydrationGoalCelebration = nil
    }

    func removeWater(amountML: Double) {
        guard entitlements.canUseHydrationTracking, amountML > 0 else { return }
        let currentML = daily?.todayWaterML ?? 0
        guard currentML > 0 else { return }

        let actualRemoveML = min(amountML, currentML)
        let now = Date()
        let envelopeID = sendCommand(.removeWater(amountML: actualRemoveML, date: now))

        pendingDailyMutations.append(WatchPendingDailyMutation(
            envelopeID: envelopeID,
            kind: .removeWater(actualRemoveML),
            sentAt: now
        ))
        refreshResolvedDaily(now: now)
        publishWidgetState()
        playHaptic(.click)
    }

    func toggleSupplement(id: UUID) {
        guard entitlements.canUseSupplementTracking, let currentDaily = daily else { return }
        guard let index = currentDaily.supplements.firstIndex(where: { $0.id == id }) else { return }

        let now = Date()
        let newValue = !currentDaily.supplements[index].isTakenToday
        let envelopeID = sendCommand(.toggleSupplement(supplementID: id, date: now, isTaken: newValue))

        pendingDailyMutations.append(WatchPendingDailyMutation(
            envelopeID: envelopeID,
            kind: .toggleSupplement(id, newValue),
            sentAt: now
        ))
        refreshResolvedDaily(now: now)
        publishWidgetState()
        playHaptic(newValue ? .success : .click)
    }

    private func refreshResolvedDaily(now: Date = .now) {
        guard entitlements.hasAnyDailyAccess else {
            daily = nil
            return
        }
        daily = WatchDailyReconciler.resolve(
            baseline: phoneDailyBaseline,
            pending: pendingDailyMutations,
            defaultGoalML: preferences.dailyWaterGoalML,
            defaultWaterUnitRaw: preferences.waterUnitRaw,
            fallbackDayKey: Self.dayKey(from: now)
        )
    }

    // MARK: - Applying Snapshots from iPhone

    private func applyIncomingSnapshot(_ snapshot: WatchSyncSnapshot) {
        entitlements = snapshot.entitlements
        preferences = snapshot.preferences
        routines = snapshot.routines
        if !snapshot.exercises.isEmpty {
            exercises = snapshot.exercises
        }

        let ackSet = Set(snapshot.acknowledgedCommandIDs ?? [])
        pendingDailyMutations = WatchDailyReconciler.prune(
            pending: pendingDailyMutations,
            acknowledgedIDs: ackSet
        )
        phoneDailyBaseline = snapshot.entitlements.hasAnyDailyAccess ? snapshot.daily : nil
        refreshResolvedDaily()

        // Reconcile active workout:
        // - If Phone has an active workout, adopt it (unless Watch has a newer local edit on the same workout).
        // - If Phone has NO active workout and our workout was mirrored from Phone, clear it.
        // - If Watch started a standalone workout offline (`!isMirroredFromPhone`), keep it until finished.
        if let phoneWorkout = snapshot.activeWorkout {
            if let local = activeWorkout, local.id == phoneWorkout.id, local.updatedAt > phoneWorkout.updatedAt {
                // Keep Watch's slightly fresher local state
            } else {
                let wasNil = activeWorkout == nil
                activeWorkout = phoneWorkout
                if selectedSetID == nil || !phoneWorkout.sets.contains(where: { $0.id == selectedSetID }) {
                    selectedSetID = phoneWorkout.firstIncompleteSetID()
                }
                if wasNil {
                    Task {
                        await WatchWorkoutHealthManager.shared.startSessionIfAuthorized(
                            workoutID: phoneWorkout.id,
                            title: phoneWorkout.title,
                            startDate: phoneWorkout.startedAt
                        )
                    }
                }
            }
        } else if let local = activeWorkout, local.isMirroredFromPhone {
            WatchWorkoutHealthManager.shared.discardSession()
            activeWorkout = nil
            selectedSetID = nil
        }

        // Reconcile rest timer from Phone
        if let phoneTimer = snapshot.restTimer, phoneTimer.isRunning {
            let differs = restTimer == nil || abs((restTimer?.endDate.timeIntervalSince(phoneTimer.endDate) ?? 99)) > 1.5
            if differs {
                restTimer = phoneTimer
                scheduleRestTimerCompletionHaptic(for: phoneTimer.endDate)
            }
        } else if snapshot.restTimer == nil, activeWorkout?.isMirroredFromPhone == true {
            restTimerCompletionTask?.cancel()
            restTimer = nil
            isRestTimerOverlayPresented = false
        }

        persistSnapshot(snapshot)
        persistLocalWorkout()
        publishWidgetState()
    }

    // MARK: - Persistence & Widget Bridge

    private func persistSnapshot(_ snapshot: WatchSyncSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: snapshotStorageKey)
        }
    }

    private func persistLocalWorkout() {
        if let activeWorkout, let data = try? JSONEncoder().encode(activeWorkout) {
            UserDefaults.standard.set(data, forKey: localWorkoutStorageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: localWorkoutStorageKey)
        }
    }

    private func loadCachedState() {
        if let data = UserDefaults.standard.data(forKey: snapshotStorageKey),
           let cached = try? JSONDecoder().decode(WatchSyncSnapshot.self, from: data) {
            entitlements = cached.entitlements
            preferences = cached.preferences
            routines = cached.routines
            if !cached.exercises.isEmpty {
                exercises = cached.exercises
            }
            phoneDailyBaseline = cached.entitlements.hasAnyDailyAccess ? cached.daily : nil
            refreshResolvedDaily()
            if let cachedTimer = cached.restTimer, cachedTimer.isRunning {
                restTimer = cachedTimer
                scheduleRestTimerCompletionHaptic(for: cachedTimer.endDate)
            }
        }

        if let workoutData = UserDefaults.standard.data(forKey: localWorkoutStorageKey),
           let cachedWorkout = try? JSONDecoder().decode(WatchWorkoutState.self, from: workoutData) {
            activeWorkout = cachedWorkout
            selectedSetID = cachedWorkout.firstIncompleteSetID()
        }
    }

    private func publishWidgetState() {
        let state = WatchWidgetSharedState(
            accentThemeRaw: effectiveAccentThemeRaw,
            isPro: entitlements.isPro,
            isWorkoutActive: activeWorkout != nil,
            activeWorkoutTitle: activeWorkout?.title,
            currentExerciseName: currentExerciseGroup?.exerciseName,
            completedSets: activeWorkout?.completedSetCount ?? 0,
            totalSets: activeWorkout?.totalSetCount ?? 0,
            restTimerEndDate: restTimer?.isRunning == true ? restTimer?.endDate : nil,
            restTimerDuration: restTimer?.isRunning == true ? restTimer?.totalDuration : nil,
            todayWaterML: entitlements.canUseHydrationTracking ? daily?.todayWaterML : nil,
            dailyWaterGoalML: entitlements.canUseHydrationTracking ? (daily?.dailyWaterGoalML ?? preferences.dailyWaterGoalML) : nil,
            waterUnitRaw: daily?.waterUnitRaw ?? preferences.waterUnitRaw,
            supplementsTaken: entitlements.canUseSupplementTracking ? daily?.supplementsTakenCount : nil,
            supplementsTotal: entitlements.canUseSupplementTracking ? daily?.supplements.count : nil,
            updatedAt: .now
        )
        state.saveToSharedDefaults()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func playHaptic(_ type: WKHapticType) {
        WKInterfaceDevice.current().play(type)
    }

    private static func dayKey(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// Compact gym-essentials fallback catalog so a first-time Watch user can start logging
    /// immediately even before syncing with iPhone.
    static let fallbackExercises: [WatchExerciseItem] = [
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!, name: "Bench Press", categoryRaw: "barbell", bodypartName: "Chest"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!, name: "Incline Dumbbell Press", categoryRaw: "dumbbell", bodypartName: "Chest"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!, name: "Squat", categoryRaw: "barbell", bodypartName: "Legs"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000004")!, name: "Deadlift", categoryRaw: "barbell", bodypartName: "Back"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000005")!, name: "Overhead Press", categoryRaw: "barbell", bodypartName: "Shoulders"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000006")!, name: "Barbell Row", categoryRaw: "barbell", bodypartName: "Back"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000007")!, name: "Pull-Up", categoryRaw: "bodyweight", bodypartName: "Back"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000008")!, name: "Lat Pulldown", categoryRaw: "cable", bodypartName: "Back"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000009")!, name: "Lateral Raise", categoryRaw: "dumbbell", bodypartName: "Shoulders"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000010")!, name: "Dumbbell Curl", categoryRaw: "dumbbell", bodypartName: "Biceps"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000011")!, name: "Tricep Pushdown", categoryRaw: "cable", bodypartName: "Triceps"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000012")!, name: "Leg Press", categoryRaw: "machine", bodypartName: "Legs"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000013")!, name: "Romanian Deadlift", categoryRaw: "barbell", bodypartName: "Legs"),
        WatchExerciseItem(id: UUID(uuidString: "10000000-0000-0000-0000-000000000014")!, name: "Cable Row", categoryRaw: "cable", bodypartName: "Back"),
    ]

    #if DEBUG
    /// Populates deterministic demo state when launched with `--screenshot-*` in Debug builds
    /// for capturing App Store screenshots on the Watch Simulator. Stripped from Release builds.
    @discardableResult
    private func applyScreenshotScenarioIfNeeded() -> Bool {
        let args = ProcessInfo.processInfo.arguments
        let scenarioArgs = [
            "--screenshot-routines",
            "--screenshot-active",
            "--screenshot-rest",
            "--screenshot-summary",
            "--screenshot-daily",
            "--screenshot-hydration-goal",
        ]
        guard let matched = scenarioArgs.first(where: { args.contains($0) }) else {
            return false
        }

        let now = Date()
        let ssID = UUID()
        let ex1 = UUID()
        let ex2 = UUID()
        let ex3 = UUID()

        entitlements = .pro
        preferences = WatchPreferences(
            accentThemeRaw: "orange",
            weightUnitRaw: "lbs",
            restTimerDurationSeconds: 90,
            intensityModeRaw: "rpe",
            timerHapticsEnabled: true,
            waterUnitRaw: "oz",
            dailyWaterGoalML: 2513.7
        )
        routines = [
            WatchRoutineSummary(id: UUID(), name: "Push Day", isStarter: false, exercises: [
                WatchRoutineExercise(id: UUID(), exerciseID: ex1, exerciseName: "Barbell Bench Press", order: 0, targetSets: 4, targetReps: 8, targetWeight: 185, supersetGroupID: nil),
                WatchRoutineExercise(id: UUID(), exerciseID: ex2, exerciseName: "Incline DB Press", order: 1, targetSets: 3, targetReps: 10, targetWeight: 65, supersetGroupID: nil),
                WatchRoutineExercise(id: UUID(), exerciseID: ex3, exerciseName: "Overhead Press", order: 2, targetSets: 3, targetReps: 8, targetWeight: 115, supersetGroupID: nil),
            ]),
            WatchRoutineSummary(id: UUID(), name: "Pull Day", isStarter: false, exercises: [
                WatchRoutineExercise(id: UUID(), exerciseID: UUID(), exerciseName: "Deadlift", order: 0, targetSets: 3, targetReps: 5, targetWeight: 315, supersetGroupID: nil),
                WatchRoutineExercise(id: UUID(), exerciseID: UUID(), exerciseName: "Barbell Row", order: 1, targetSets: 4, targetReps: 8, targetWeight: 165, supersetGroupID: nil),
                WatchRoutineExercise(id: UUID(), exerciseID: UUID(), exerciseName: "Pull-Ups", order: 2, targetSets: 3, targetReps: 10, targetWeight: 0, supersetGroupID: nil),
            ]),
            WatchRoutineSummary(id: UUID(), name: "Leg Day", isStarter: false, exercises: [
                WatchRoutineExercise(id: UUID(), exerciseID: UUID(), exerciseName: "Barbell Squat", order: 0, targetSets: 4, targetReps: 6, targetWeight: 245, supersetGroupID: nil),
                WatchRoutineExercise(id: UUID(), exerciseID: UUID(), exerciseName: "Romanian Deadlift", order: 1, targetSets: 3, targetReps: 8, targetWeight: 185, supersetGroupID: nil),
                WatchRoutineExercise(id: UUID(), exerciseID: UUID(), exerciseName: "Leg Press", order: 2, targetSets: 3, targetReps: 12, targetWeight: 360, supersetGroupID: nil),
            ]),
        ]
        daily = WatchDailySnapshot(
            dayKey: Self.dayKey(from: now),
            todayWaterML: 1892.7,
            dailyWaterGoalML: 2513.7,
            waterUnitRaw: "oz",
            supplements: [
                WatchSupplementItem(id: UUID(), name: "Creatine", dosage: "5 g", timeOfDayRaw: "anytime", iconName: "bolt.fill", colorHex: "#10B981", isTakenToday: true),
                WatchSupplementItem(id: UUID(), name: "Vitamin D3", dosage: "5000 IU", timeOfDayRaw: "morning", iconName: "sun.max.fill", colorHex: "#F59E0B", isTakenToday: true),
                WatchSupplementItem(id: UUID(), name: "Omega-3", dosage: "2000 mg", timeOfDayRaw: "morning", iconName: "drop.fill", colorHex: "#0EA5E9", isTakenToday: false),
                WatchSupplementItem(id: UUID(), name: "Magnesium", dosage: "400 mg", timeOfDayRaw: "evening", iconName: "moon.stars.fill", colorHex: "#8B5CF6", isTakenToday: false),
            ]
        )

        let activeSet2 = WatchSetSnapshot(
            id: UUID(),
            exerciseID: ex1,
            exerciseName: "Barbell Bench Press",
            order: 1,
            exerciseOrder: 0,
            weight: 185,
            reps: 8,
            isCompleted: false,
            setTypeRaw: "working",
            intensityMetricRaw: "rpe",
            intensityValue: 8.5,
            supersetGroupID: ssID
        )
        let sampleWorkout = WatchWorkoutState(
            id: UUID(),
            title: "Push Day",
            startedAt: now.addingTimeInterval(-1420),
            updatedAt: now,
            sets: [
                WatchSetSnapshot(id: UUID(), exerciseID: ex1, exerciseName: "Barbell Bench Press", order: 0, exerciseOrder: 0, weight: 185, reps: 8, isCompleted: true, setTypeRaw: "working", intensityMetricRaw: "rpe", intensityValue: 8.0, supersetGroupID: ssID),
                activeSet2,
                WatchSetSnapshot(id: UUID(), exerciseID: ex1, exerciseName: "Barbell Bench Press", order: 2, exerciseOrder: 0, weight: 185, reps: 8, isCompleted: false, setTypeRaw: "working", supersetGroupID: ssID),
                WatchSetSnapshot(id: UUID(), exerciseID: ex2, exerciseName: "Incline DB Press", order: 0, exerciseOrder: 1, weight: 65, reps: 10, isCompleted: false, setTypeRaw: "working", supersetGroupID: ssID),
            ],
            isMirroredFromPhone: true
        )

        activeWorkout = nil
        selectedSetID = nil
        restTimer = nil
        isRestTimerOverlayPresented = false
        completionSummary = nil
        requestedTab = .lift

        switch matched {
        case "--screenshot-routines":
            requestedTab = .lift
        case "--screenshot-active":
            activeWorkout = sampleWorkout
            selectedSetID = activeSet2.id
        case "--screenshot-rest":
            activeWorkout = sampleWorkout
            selectedSetID = activeSet2.id
            restTimer = WatchRestTimerState(
                endDate: now.addingTimeInterval(76),
                exerciseName: "Barbell Bench Press",
                totalDuration: 90
            )
            isRestTimerOverlayPresented = true
        case "--screenshot-summary":
            completionSummary = WatchCompletionSummary(
                title: "Push Day",
                duration: 2535,
                completedSets: 12,
                totalVolume: 18450,
                unitLabel: "lbs",
                averageHeartRate: 134,
                activeCalories: 312
            )
        case "--screenshot-daily":
            requestedTab = .daily
        case "--screenshot-hydration-goal":
            requestedTab = .daily
            hydrationGoalCelebration = WatchHydrationCelebration(
                totalFormatted: "88 oz",
                goalFormatted: "85 oz"
            )
        default:
            break
        }

        return true
    }
    #endif
}

// MARK: - WCSessionDelegate

extension WatchStore: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if let error {
            print("Watch WCSession activation failed: \(error)")
        }
        let receivedContext = session.receivedApplicationContext
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if let snapshot = WatchSyncSnapshot.decode(from: receivedContext) {
                self.applyIncomingSnapshot(snapshot)
            }
            if activationState == .activated {
                self.requestSyncFromPhone()
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if reachable {
                self.requestSyncFromPhone()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let snapshot = WatchSyncSnapshot.decode(from: applicationContext) else { return }
        Task { @MainActor in
            self.applyIncomingSnapshot(snapshot)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let snapshot = WatchSyncSnapshot.decode(from: message) else { return }
        Task { @MainActor in
            self.applyIncomingSnapshot(snapshot)
        }
    }
}
