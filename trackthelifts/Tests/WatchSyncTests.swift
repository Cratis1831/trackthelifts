import SwiftData
import XCTest
@testable import trackthelifts

@MainActor
final class WatchSyncTests: XCTestCase {
    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([
            Workout.self, Exercise.self, Bodypart.self,
            ExerciseSet.self, WorkoutTemplate.self, WorkoutTemplateExercise.self,
            Supplement.self, SupplementLog.self, BodyWeightEntry.self, WaterEntry.self,
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [config])
    }

    // MARK: - Free vs Pro Entitlements & Preferences

    func testFreeTierWatchEntitlementsAndPolicy() {
        let entitlements = WatchSyncBuilder.entitlements(tier: .free)
        XCTAssertFalse(entitlements.isPro)
        XCTAssertFalse(entitlements.canUseAccentThemes)
        XCTAssertFalse(entitlements.canUseEffortTracking)
        XCTAssertFalse(entitlements.canUseSupersets)
        XCTAssertFalse(entitlements.canUseHydrationTracking)
        XCTAssertFalse(entitlements.canUseSupplementTracking)
        XCTAssertFalse(entitlements.hasAnyDailyAccess)

        var prefs = WatchPreferences.default
        prefs.accentThemeRaw = "orange"
        prefs.intensityModeRaw = "rpe"

        XCTAssertEqual(prefs.effectiveAccentThemeRaw(entitlements: entitlements), "indigo")
        XCTAssertEqual(prefs.effectiveIntensityModeRaw(entitlements: entitlements), "none")
    }

    func testProTierWatchEntitlementsAndPolicy() {
        let entitlements = WatchSyncBuilder.entitlements(tier: .pro)
        XCTAssertTrue(entitlements.isPro)
        XCTAssertTrue(entitlements.canUseAccentThemes)
        XCTAssertTrue(entitlements.canUseEffortTracking)
        XCTAssertTrue(entitlements.canUseSupersets)
        XCTAssertTrue(entitlements.canUseHydrationTracking)
        XCTAssertTrue(entitlements.canUseSupplementTracking)
        XCTAssertTrue(entitlements.hasAnyDailyAccess)

        var prefs = WatchPreferences.default
        prefs.accentThemeRaw = "orange"
        prefs.intensityModeRaw = "rpe"

        XCTAssertEqual(prefs.effectiveAccentThemeRaw(entitlements: entitlements), "orange")
        XCTAssertEqual(prefs.effectiveIntensityModeRaw(entitlements: entitlements), "rpe")
    }

    func testFreeSnapshotOmitsDailyAndStripsSupersets() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let bench = Exercise(name: "Bench Press")
        let row = Exercise(name: "Barbell Row")
        let template = WorkoutTemplate(name: "Upper")
        let supersetID = UUID()
        let te1 = WorkoutTemplateExercise(order: 0, targetSets: 3, targetReps: 8, targetWeight: 185, supersetGroupID: supersetID, template: template, exercise: bench)
        let te2 = WorkoutTemplateExercise(order: 1, targetSets: 3, targetReps: 8, targetWeight: 155, supersetGroupID: supersetID, template: template, exercise: row)
        template.templateExercises = [te1, te2]

        let water = WaterEntry(date: .now, amountML: 500)
        let supp = Supplement(name: "Creatine", dosage: "5 g")

        context.insert(bench)
        context.insert(row)
        context.insert(template)
        context.insert(te1)
        context.insert(te2)
        context.insert(water)
        context.insert(supp)
        try context.save()

        let freeSnapshot = WatchSyncBuilder.buildSnapshot(
            in: context,
            entitlements: .free,
            preferences: .default,
            activeWorkout: nil,
            restTimer: nil
        )
        XCTAssertNil(freeSnapshot.daily)
        XCTAssertEqual(freeSnapshot.routines.count, 1)
        XCTAssertNil(freeSnapshot.routines.first?.exercises.first?.supersetGroupID)

        let proSnapshot = WatchSyncBuilder.buildSnapshot(
            in: context,
            entitlements: .pro,
            preferences: .default,
            activeWorkout: nil,
            restTimer: nil
        )
        XCTAssertNotNil(proSnapshot.daily)
        XCTAssertEqual(proSnapshot.daily?.todayWaterML, 500)
        XCTAssertEqual(proSnapshot.daily?.supplements.count, 1)
        XCTAssertEqual(proSnapshot.routines.first?.exercises.first?.supersetGroupID, supersetID)
    }

    // MARK: - Next Set & Superset Flow

    func testNextSetAlternatesForProSupersetsAndSequentialForFree() {
        let ssID = UUID()
        let benchID = UUID()
        let rowID = UUID()

        let s1 = WatchSetSnapshot(id: UUID(), exerciseID: benchID, exerciseName: "Bench", order: 0, exerciseOrder: 0, weight: 185, reps: 8, isCompleted: true, setTypeRaw: "working", supersetGroupID: ssID)
        let s2 = WatchSetSnapshot(id: UUID(), exerciseID: benchID, exerciseName: "Bench", order: 1, exerciseOrder: 0, weight: 185, reps: 8, isCompleted: false, setTypeRaw: "working", supersetGroupID: ssID)
        let r1 = WatchSetSnapshot(id: UUID(), exerciseID: rowID, exerciseName: "Row", order: 0, exerciseOrder: 1, weight: 155, reps: 8, isCompleted: false, setTypeRaw: "working", supersetGroupID: ssID)

        let workout = WatchWorkoutState(
            id: UUID(),
            title: "Upper",
            startedAt: .now,
            updatedAt: .now,
            sets: [s1, s2, r1],
            isMirroredFromPhone: false
        )

        // Pro with supersets enabled: jumps to partner exercise (Row set 1)
        XCTAssertEqual(workout.nextSetID(after: s1.id, supersetsEnabled: true), r1.id)
        // Free: stays sequential on same exercise (Bench set 2)
        XCTAssertEqual(workout.nextSetID(after: s1.id, supersetsEnabled: false), s2.id)
    }

    // MARK: - Standalone Watch Workout Import & HealthKit Deduplication

    func testStandaloneWatchFinishImportsWorkoutAndPreservesHealthKitUUID() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let squat = Exercise(name: "Squat")
        context.insert(squat)
        try context.save()

        let watchWorkoutID = UUID()
        let hkUUID = UUID()
        let setSnapshot = WatchSetSnapshot(
            id: UUID(),
            exerciseID: squat.id,
            exerciseName: "Squat",
            order: 0,
            exerciseOrder: 0,
            weight: 225,
            reps: 5,
            isCompleted: true,
            setTypeRaw: "working",
            intensityMetricRaw: "rpe",
            intensityValue: 8.5
        )
        let watchWorkout = WatchWorkoutState(
            id: watchWorkoutID,
            title: "Leg Day",
            startedAt: Date().addingTimeInterval(-1800),
            updatedAt: .now,
            sets: [setSnapshot],
            isMirroredFromPhone: false
        )

        let result = WatchCommandProcessor.apply(
            .finishWorkout(workout: watchWorkout, completedAt: .now, healthKitWorkoutUUID: hkUUID),
            in: context,
            entitlements: .pro
        )

        XCTAssertTrue(result.didEndActiveWorkout)
        // Watch already saved to Apple Health -> iPhone must NOT export a duplicate!
        XCTAssertNil(result.completedWorkoutIDNeedingHealthKitExport)

        let fetched = try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.id == watchWorkoutID }))
        let saved = try XCTUnwrap(fetched.first)
        XCTAssertFalse(saved.isActive)
        XCTAssertNotNil(saved.completedAt)
        XCTAssertEqual(saved.healthKitWorkoutUUID, hkUUID)
        XCTAssertEqual(saved.exerciseSets?.count, 1)
        XCTAssertEqual(saved.exerciseSets?.first?.weight, 225)
        XCTAssertEqual(saved.exerciseSets?.first?.reps, 5)
        XCTAssertEqual(saved.exerciseSets?.first?.intensityValue, 8.5)
    }

    // MARK: - Pro Daily Quick-Actions Defense-in-Depth Gating

    func testDailyCommandsGatedByProEntitlements() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let creatine = Supplement(name: "Creatine", dosage: "5 g")
        context.insert(creatine)
        try context.save()

        // Free tier commands are ignored
        WatchCommandProcessor.apply(
            .logWater(entryID: UUID(), amountML: 500, date: .now),
            in: context,
            entitlements: .free
        )
        WatchCommandProcessor.apply(
            .toggleSupplement(supplementID: creatine.id, date: .now, isTaken: true),
            in: context,
            entitlements: .free
        )

        XCTAssertEqual(try context.fetch(FetchDescriptor<WaterEntry>()).count, 0)
        XCTAssertFalse(creatine.isTaken(on: DateKey.string(from: .now)))

        // Pro tier commands persist cleanly
        WatchCommandProcessor.apply(
            .logWater(entryID: UUID(), amountML: 500, date: .now),
            in: context,
            entitlements: .pro
        )
        WatchCommandProcessor.apply(
            .toggleSupplement(supplementID: creatine.id, date: .now, isTaken: true),
            in: context,
            entitlements: .pro
        )

        XCTAssertEqual(try context.fetch(FetchDescriptor<WaterEntry>()).count, 1)
        XCTAssertTrue(creatine.isTaken(on: DateKey.string(from: .now)))
    }

    // MARK: - Payload Serialization Round-Trip

    func testSnapshotAndCommandEnvelopeRoundTrip() throws {
        let snapshot = WatchSyncSnapshot(
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            entitlements: .pro,
            preferences: .default,
            routines: [],
            exercises: [],
            activeWorkout: nil,
            restTimer: WatchRestTimerState(endDate: Date(timeIntervalSince1970: 1_700_000_090), exerciseName: "Bench Press", totalDuration: 90),
            daily: nil
        )
        let dict = try XCTUnwrap(snapshot.encodedDictionary())
        let decoded = WatchSyncSnapshot.decode(from: dict)
        XCTAssertEqual(decoded, snapshot)

        let envelope = WatchCommandEnvelope(
            sentAt: Date(timeIntervalSince1970: 1_700_000_005),
            command: .logWater(entryID: UUID(), amountML: 350, date: Date(timeIntervalSince1970: 1_700_000_005))
        )
        let cmdDict = try XCTUnwrap(envelope.encodedDictionary())
        let decodedCmd = WatchCommandEnvelope.decode(from: cmdDict)
        XCTAssertEqual(decodedCmd, envelope)
    }

    // MARK: - Full End-to-End Mirrored Workout Lifecycle

    func testEndToEndMirroredWorkoutLifecycleFromPhoneToWatchAndBack() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let bench = Exercise(name: "Barbell Bench Press")
        let press = Exercise(name: "Overhead Press")
        context.insert(bench)
        context.insert(press)

        let workout = Workout(title: "Push Day", date: .now, isActive: true)
        let set1 = ExerciseSet(weight: 185, reps: 8, order: 0, exerciseOrder: 0, exercise: bench, workout: workout)
        workout.exerciseSets = [set1]
        context.insert(workout)
        context.insert(set1)
        try context.save()

        // 1. iPhone builds snapshot -> Watch receives active workout
        let initialSnapshot = WatchSyncBuilder.buildSnapshot(
            in: context,
            entitlements: .pro,
            preferences: .default,
            activeWorkout: workout,
            restTimer: nil
        )
        let activeOnWatch = try XCTUnwrap(initialSnapshot.activeWorkout)
        XCTAssertEqual(activeOnWatch.id, workout.id)
        XCTAssertEqual(activeOnWatch.sets.count, 1)
        XCTAssertEqual(activeOnWatch.sets[0].weight, 185)

        // 2. Watch edits weight/reps, classifies as failure, logs RPE 9, and completes set
        let setUpdate = WatchSetUpdate(
            setID: set1.id,
            exerciseID: bench.id,
            exerciseName: bench.name,
            order: 0,
            exerciseOrder: 0,
            weight: 190,
            reps: 9,
            isCompleted: true,
            setTypeRaw: SetClassification.failure.rawValue,
            intensityMetricRaw: IntensityMetric.rpe.rawValue,
            intensityValue: 9.0,
            supersetGroupID: nil
        )
        let updateResult = WatchCommandProcessor.apply(
            .updateSet(workoutID: workout.id, update: setUpdate),
            in: context,
            entitlements: .pro
        )
        XCTAssertTrue(updateResult.didMutateActiveWorkout)
        XCTAssertEqual(set1.weight, 190)
        XCTAssertEqual(set1.reps, 9)
        XCTAssertTrue(set1.isCompleted)
        XCTAssertEqual(set1.classification, .failure)
        XCTAssertEqual(set1.intensityMetric, .rpe)
        XCTAssertEqual(set1.intensityValue, 9.0)

        // 3. Watch adds a second set on Bench Press and adds Overhead Press
        let extraSetID = UUID()
        WatchCommandProcessor.apply(
            .addSet(
                workoutID: workout.id,
                set: WatchSetSnapshot(
                    id: extraSetID,
                    exerciseID: bench.id,
                    exerciseName: bench.name,
                    order: 1,
                    exerciseOrder: 0,
                    weight: 190,
                    reps: 8,
                    isCompleted: true,
                    setTypeRaw: "working"
                )
            ),
            in: context,
            entitlements: .pro
        )
        let ohpSetID = UUID()
        WatchCommandProcessor.apply(
            .addExercise(
                workoutID: workout.id,
                set: WatchSetSnapshot(
                    id: ohpSetID,
                    exerciseID: press.id,
                    exerciseName: press.name,
                    order: 0,
                    exerciseOrder: 1,
                    weight: 95,
                    reps: 10,
                    isCompleted: true,
                    setTypeRaw: "working"
                )
            ),
            in: context,
            entitlements: .pro
        )
        XCTAssertEqual(workout.exerciseSets?.count, 3)

        // 4. Duplicate addSet delivery is idempotent
        WatchCommandProcessor.apply(
            .addSet(
                workoutID: workout.id,
                set: WatchSetSnapshot(
                    id: extraSetID,
                    exerciseID: bench.id,
                    exerciseName: bench.name,
                    order: 1,
                    exerciseOrder: 0,
                    weight: 190,
                    reps: 8,
                    isCompleted: true,
                    setTypeRaw: "working"
                )
            ),
            in: context,
            entitlements: .pro
        )
        XCTAssertEqual(workout.exerciseSets?.count, 3)

        // 5. Watch finishes workout without Watch HealthKit UUID -> iPhone flags it for HealthKit export
        let rebuilt = WatchSyncBuilder.buildWorkoutState(
            from: workout,
            in: context,
            unitLabel: "lbs",
            supersetsEnabled: true
        )
        let finishResult = WatchCommandProcessor.apply(
            .finishWorkout(workout: rebuilt, completedAt: .now, healthKitWorkoutUUID: nil),
            in: context,
            entitlements: .pro
        )
        XCTAssertTrue(finishResult.didEndActiveWorkout)
        XCTAssertEqual(finishResult.completedWorkoutIDNeedingHealthKitExport, workout.id)
        XCTAssertFalse(workout.isActive)
        XCTAssertNotNil(workout.completedAt)
    }

    func testCancelWorkoutFromWatchDeletesActiveSession() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let workout = Workout(title: "Abandoned", date: .now, isActive: true)
        context.insert(workout)
        try context.save()

        let result = WatchCommandProcessor.apply(
            .cancelWorkout(workoutID: workout.id),
            in: context,
            entitlements: .free
        )
        XCTAssertTrue(result.didEndActiveWorkout)
        let remaining = try context.fetch(FetchDescriptor<Workout>())
        XCTAssertTrue(remaining.isEmpty)
    }

    func testWorkoutSnapshotUsesLatestSetUpdatedAtForSyncFreshness() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let earlier = Date(timeIntervalSince1970: 1_700_000_000)
        let later = Date(timeIntervalSince1970: 1_700_000_500)
        let bench = Exercise(name: "Bench Press")
        let workout = Workout(title: "Chest", date: earlier, createdAt: earlier, updatedAt: earlier)
        let set = ExerciseSet(weight: 135, reps: 10, order: 0, exercise: bench, workout: workout, createdAt: earlier, updatedAt: later)
        workout.exerciseSets = [set]
        context.insert(bench)
        context.insert(workout)
        context.insert(set)
        try context.save()

        let state = WatchSyncBuilder.buildWorkoutState(
            from: workout,
            in: context,
            unitLabel: "lbs",
            supersetsEnabled: false
        )
        XCTAssertEqual(state.updatedAt, later)
    }

    func testSupplementToggleOffAndIdempotentWaterLogging() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let creatine = Supplement(name: "Creatine", dosage: "5 g")
        context.insert(creatine)
        try context.save()

        let today = Date()
        let dayKey = DateKey.string(from: today)

        WatchCommandProcessor.apply(
            .toggleSupplement(supplementID: creatine.id, date: today, isTaken: true),
            in: context,
            entitlements: .pro
        )
        XCTAssertTrue(creatine.isTaken(on: dayKey))

        WatchCommandProcessor.apply(
            .toggleSupplement(supplementID: creatine.id, date: today, isTaken: false),
            in: context,
            entitlements: .pro
        )
        XCTAssertFalse(creatine.isTaken(on: dayKey))

        // Duplicate water entry ID is never double-inserted
        let entryID = UUID()
        WatchCommandProcessor.apply(.logWater(entryID: entryID, amountML: 500, date: today), in: context, entitlements: .pro)
        WatchCommandProcessor.apply(.logWater(entryID: entryID, amountML: 500, date: today), in: context, entitlements: .pro)
        XCTAssertEqual(try context.fetch(FetchDescriptor<WaterEntry>()).count, 1)
    }

    func testFreeTrialGetsProWatchFeatures() {
        let trialEntitlements = WatchSyncBuilder.entitlements(tier: .pro, isInFreeTrial: true)
        XCTAssertTrue(trialEntitlements.isPro)
        XCTAssertTrue(trialEntitlements.canUseAccentThemes)
        XCTAssertTrue(trialEntitlements.canUseEffortTracking)
        XCTAssertTrue(trialEntitlements.canUseSupersets)
        XCTAssertTrue(trialEntitlements.canUseHydrationTracking)
        XCTAssertTrue(trialEntitlements.canUseSupplementTracking)
    }

    func testWatchCompanionDiscoveryBannerPolicy() {
        // Shows ONLY when paired, not installed, onboarding done, no higher-priority cards, not dismissed
        XCTAssertTrue(WatchCompanionDiscoveryPolicy.shouldShowInstallBanner(
            hasCompletedOnboarding: true,
            showsWhatsNew: false,
            showsCloudSyncAnnouncement: false,
            isPaired: true,
            isWatchAppInstalled: false,
            hasSeenAnnouncement: false
        ))

        // Hidden when no Watch paired
        XCTAssertFalse(WatchCompanionDiscoveryPolicy.shouldShowInstallBanner(
            hasCompletedOnboarding: true,
            showsWhatsNew: false,
            showsCloudSyncAnnouncement: false,
            isPaired: false,
            isWatchAppInstalled: false,
            hasSeenAnnouncement: false
        ))

        // Hidden when Watch app already installed
        XCTAssertFalse(WatchCompanionDiscoveryPolicy.shouldShowInstallBanner(
            hasCompletedOnboarding: true,
            showsWhatsNew: false,
            showsCloudSyncAnnouncement: false,
            isPaired: true,
            isWatchAppInstalled: true,
            hasSeenAnnouncement: false
        ))

        // Hidden while What's New or iCloud announcement is showing, or once dismissed
        XCTAssertFalse(WatchCompanionDiscoveryPolicy.shouldShowInstallBanner(
            hasCompletedOnboarding: true,
            showsWhatsNew: true,
            showsCloudSyncAnnouncement: false,
            isPaired: true,
            isWatchAppInstalled: false,
            hasSeenAnnouncement: false
        ))
        XCTAssertFalse(WatchCompanionDiscoveryPolicy.shouldShowInstallBanner(
            hasCompletedOnboarding: true,
            showsWhatsNew: false,
            showsCloudSyncAnnouncement: true,
            isPaired: true,
            isWatchAppInstalled: false,
            hasSeenAnnouncement: false
        ))
        XCTAssertFalse(WatchCompanionDiscoveryPolicy.shouldShowInstallBanner(
            hasCompletedOnboarding: true,
            showsWhatsNew: false,
            showsCloudSyncAnnouncement: false,
            isPaired: true,
            isWatchAppInstalled: false,
            hasSeenAnnouncement: true
        ))
    }

    func testDeleteSetFromWatchRemovesRenumberingAndPreservesExerciseNote() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let bench = Exercise(name: "Barbell Bench Press")
        let workout = Workout(title: "Push Day", date: .now, isActive: true)
        let set1 = ExerciseSet(weight: 185, reps: 8, order: 0, exerciseOrder: 0, exercise: bench, workout: workout, isCompleted: true, exerciseNote: "Pause at chest")
        let set2 = ExerciseSet(weight: 185, reps: 8, order: 1, exerciseOrder: 0, exercise: bench, workout: workout, isCompleted: false)
        let set3 = ExerciseSet(weight: 185, reps: 8, order: 2, exerciseOrder: 0, exercise: bench, workout: workout, isCompleted: false)
        workout.exerciseSets = [set1, set2, set3]
        context.insert(bench)
        context.insert(workout)
        context.insert(set1)
        context.insert(set2)
        context.insert(set3)
        try context.save()

        let result = WatchCommandProcessor.apply(
            .deleteSet(workoutID: workout.id, setID: set1.id),
            in: context,
            entitlements: .free
        )
        XCTAssertTrue(result.didMutateActiveWorkout)

        let remaining = (workout.exerciseSets ?? []).sorted { $0.order < $1.order }
        XCTAssertEqual(remaining.count, 2)
        XCTAssertEqual(remaining[0].id, set2.id)
        XCTAssertEqual(remaining[0].order, 0)
        XCTAssertEqual(remaining[1].id, set3.id)
        XCTAssertEqual(remaining[1].order, 1)
        XCTAssertEqual(workout.exerciseNote(for: bench.name), "Pause at chest")
    }

    func testRapidWaterTapsDoNotBounceWhenEarlierSnapshotArrives() {
        let env1 = UUID()
        let env2 = UUID()
        let now = Date()

        // Start at 0 ml, user taps +250 ml twice rapidly
        var pending = [
            WatchPendingDailyMutation(envelopeID: env1, kind: .addWater(250), sentAt: now),
            WatchPendingDailyMutation(envelopeID: env2, kind: .addWater(250), sentAt: now.addingTimeInterval(0.2)),
        ]

        // Immediately after both taps (before any iPhone snapshot arrives): shows 500 ml
        let optimistic = WatchDailyReconciler.resolve(
            baseline: WatchDailySnapshot(dayKey: "2026-12-27", todayWaterML: 0, dailyWaterGoalML: 2500, waterUnitRaw: "ml", supplements: []),
            pending: pending,
            defaultGoalML: 2500,
            defaultWaterUnitRaw: "ml",
            fallbackDayKey: "2026-12-27"
        )
        XCTAssertEqual(optimistic?.todayWaterML, 500)

        // iPhone finishes processing env1 ONLY and pushes snapshot (250 ml, ack: [env1])
        pending = WatchDailyReconciler.prune(pending: pending, acknowledgedIDs: [env1], now: now.addingTimeInterval(0.4))
        let afterFirstAck = WatchDailyReconciler.resolve(
            baseline: WatchDailySnapshot(dayKey: "2026-12-27", todayWaterML: 250, dailyWaterGoalML: 2500, waterUnitRaw: "ml", supplements: []),
            pending: pending,
            defaultGoalML: 2500,
            defaultWaterUnitRaw: "ml",
            fallbackDayKey: "2026-12-27"
        )
        // Must stay at 500 ml (NO bounce back to 250 ml!)
        XCTAssertEqual(afterFirstAck?.todayWaterML, 500)

        // iPhone finishes env2 and pushes snapshot (500 ml, ack: [env1, env2])
        pending = WatchDailyReconciler.prune(pending: pending, acknowledgedIDs: [env1, env2], now: now.addingTimeInterval(0.6))
        XCTAssertTrue(pending.isEmpty)
        let afterSecondAck = WatchDailyReconciler.resolve(
            baseline: WatchDailySnapshot(dayKey: "2026-12-27", todayWaterML: 500, dailyWaterGoalML: 2500, waterUnitRaw: "ml", supplements: []),
            pending: pending,
            defaultGoalML: 2500,
            defaultWaterUnitRaw: "ml",
            fallbackDayKey: "2026-12-27"
        )
        XCTAssertEqual(afterSecondAck?.todayWaterML, 500)
    }

    func testRemoveWaterTrimsAndDeletesEntriesAndRespectsProGate() throws {
        let container = try makeInMemoryContainer()
        let context = container.mainContext

        let t1 = Date()
        let t2 = t1.addingTimeInterval(10)
        let e1 = WaterEntry(date: t1, amountML: 250, label: "Apple Watch")
        let e2 = WaterEntry(date: t2, amountML: 500, label: "Apple Watch")
        context.insert(e1)
        context.insert(e2)
        try context.save()

        // Free tier cannot mutate hydration
        WatchCommandProcessor.apply(.removeWater(amountML: 250, date: t2), in: context, entitlements: .free)
        XCTAssertEqual((try context.fetch(FetchDescriptor<WaterEntry>())).reduce(0) { $0 + $1.amountML }, 750)

        // Pro tier trims 250 ml from newest entry (500 -> 250)
        WatchCommandProcessor.apply(.removeWater(amountML: 250, date: t2), in: context, entitlements: .pro)
        var entries = try context.fetch(FetchDescriptor<WaterEntry>())
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries.reduce(0) { $0 + $1.amountML }, 500)

        // Removing 300 ml deletes the remaining 250 ml of e2 and trims 50 ml off e1 -> 200 ml left
        WatchCommandProcessor.apply(.removeWater(amountML: 300, date: t2), in: context, entitlements: .pro)
        entries = try context.fetch(FetchDescriptor<WaterEntry>())
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.amountML, 200)
    }
}
