//
//  WatchActiveWorkoutView.swift
//  TrackTheLiftsWatch
//

import SwiftUI

/// 3-page Apple Workout-inspired gym experience:
/// - Left: Session Controls & Live Metrics (Finish / Rest / Discard)
/// - Center (Default): Ultra-fast Set Logger (Digital Crown + large +/- controls + 1-tap Complete Set)
/// - Right: Exercises List (+ Add Set / + Add Exercise)
struct WatchActiveWorkoutView: View {
    private enum ActivePage: Hashable {
        case controls
        case logger
        case exercises
    }

    private enum InputField: String, Hashable, Identifiable {
        case weight
        case reps

        var id: String { rawValue }
    }

    @Environment(WatchStore.self) private var store
    @Environment(WatchWorkoutHealthManager.self) private var healthManager

    @State private var selectedPage: ActivePage = .logger
    @State private var activeField: InputField = .weight
    @State private var weightStepIndex: Int = 1
    @State private var crownWeight: Double = 0
    @State private var crownReps: Double = 0
    @State private var showExercisePicker = false
    @State private var showSetManager = false
    @State private var keypadField: InputField?
    @State private var showDiscardConfirm = false
    @State private var showEffortSheet = false
    @State private var isFinishing = false

    private var weightStepOptions: [Double] {
        store.preferences.isKilograms ? [1.0, 2.5, 5.0, 10.0] : [2.5, 5.0, 10.0, 25.0]
    }

    private var weightStep: Double {
        let options = weightStepOptions
        return options[weightStepIndex % options.count]
    }

    var body: some View {
        @Bindable var bindableStore = store

        ZStack {
            TabView(selection: $selectedPage) {
                controlsPage
                    .tag(ActivePage.controls)

                loggerPage
                    .tag(ActivePage.logger)

                exercisesPage
                    .tag(ActivePage.exercises)
            }
            .tabViewStyle(.page)

            if store.isRestTimerOverlayPresented, let timer = store.restTimer, timer.isRunning {
                WatchRestTimerOverlay(timer: timer)
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .animation(.easeOut(duration: 0.16), value: store.isRestTimerOverlayPresented)
        .sheet(isPresented: $showExercisePicker) {
            WatchExercisePickerView { exercise in
                store.addExercise(exercise)
                showExercisePicker = false
                selectedPage = .logger
            }
        }
        .sheet(isPresented: $showSetManager) {
            WatchSetManagerSheet()
        }
        .sheet(item: $keypadField) { field in
            if let set = store.selectedSet {
                WatchNumberPadSheet(
                    title: field == .weight ? "Weight" : "Reps",
                    unitLabel: field == .weight ? store.preferences.weightUnitLabel : "reps",
                    initialValue: field == .weight ? set.weight : Double(set.reps),
                    allowDecimal: field == .weight,
                    maxValue: field == .weight ? 2000 : 999,
                    accentColor: store.accentColor,
                    onAccentColor: store.onAccentColor
                ) { committed in
                    if field == .weight {
                        store.updateWeight(for: set.id, weight: committed)
                    } else {
                        store.updateReps(for: set.id, reps: Int(committed.rounded()))
                    }
                    syncCrownValuesFromSelectedSet()
                }
            }
        }
        .sheet(isPresented: $showEffortSheet) {
            if let set = store.selectedSet, store.effectiveIntensityModeRaw != "none" {
                WatchEffortPickerSheet(
                    modeRaw: store.effectiveIntensityModeRaw,
                    currentValue: set.intensityValue,
                    accentColor: store.accentColor
                ) { value in
                    store.setIntensity(
                        for: set.id,
                        metricRaw: store.effectiveIntensityModeRaw,
                        value: value
                    )
                    showEffortSheet = false
                }
            }
        }
        .confirmationDialog(
            "Discard workout?",
            isPresented: $showDiscardConfirm,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) {
                store.cancelWorkout()
            }
            Button("Keep Lifting", role: .cancel) {}
        }
        .onChange(of: store.selectedSetID) { _, _ in
            syncCrownValuesFromSelectedSet()
        }
        .onAppear {
            syncCrownValuesFromSelectedSet()
        }
    }

    // MARK: - Center Page: Fast Set Logger

    private var loggerPage: some View {
        VStack(spacing: 6) {
            compactHUD

            if let set = store.selectedSet, let group = store.currentExerciseGroup {
                // Full-width exercise title so long names stay readable even on 40mm watches
                HStack(spacing: 5) {
                    if store.entitlements.canUseSupersets, group.supersetGroupID != nil {
                        Text("SS")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(store.onAccentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(store.accentColor)
                            .clipShape(Capsule())
                            .fixedSize()
                    }

                    Button {
                        selectedPage = .exercises
                    } label: {
                        Text(group.exerciseName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WatchDesign.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    // Set index pill — tap to view/jump to any set (including completed), delete, add, or classify
                    Button {
                        showSetManager = true
                    } label: {
                        HStack(spacing: 2) {
                            if let badge = set.setBadgeText {
                                Text(badge)
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(set.setTypeRaw == "warmup" ? Color.blue : Color.red)
                            }
                            Text("S\(set.order + 1)/\(group.sets.count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(WatchDesign.textSecondary)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(WatchDesign.textTertiary)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(WatchDesign.elevatedSurface)
                        .clipShape(Capsule())
                        .fixedSize()
                    }
                    .buttonStyle(.plain)
                }

                // Weight & Reps dual tiles with Digital Crown binding
                HStack(spacing: 6) {
                    weightTile(set: set)
                    repsTile(set: set)
                }

                // Quick +/- stepper bar for whichever tile is active
                HStack(spacing: 5) {
                    stepButton(systemImage: "minus") {
                        if activeField == .weight {
                            store.adjustWeight(for: set.id, delta: -weightStep)
                        } else {
                            store.adjustReps(for: set.id, delta: -1)
                        }
                        syncCrownValuesFromSelectedSet()
                    }

                    if activeField == .weight {
                        Button {
                            weightStepIndex = (weightStepIndex + 1) % weightStepOptions.count
                        } label: {
                            Text("±\(WatchDesign.formatWeight(weightStep))")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(WatchDesign.textSecondary)
                                .frame(minWidth: 38, minHeight: 28)
                                .background(WatchDesign.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    stepButton(systemImage: "plus") {
                        if activeField == .weight {
                            store.adjustWeight(for: set.id, delta: weightStep)
                        } else {
                            store.adjustReps(for: set.id, delta: 1)
                        }
                        syncCrownValuesFromSelectedSet()
                    }
                }

                // Primary 1-tap Complete Set CTA
                Button {
                    store.toggleCompleteSet(set.id)
                    syncCrownValuesFromSelectedSet()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: set.isCompleted ? "checkmark.circle.fill" : "checkmark")
                            .font(.system(size: 13, weight: .bold))
                        Text(set.isCompleted ? "Completed" : "Complete Set")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(set.isCompleted ? Color.green : store.onAccentColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        set.isCompleted
                            ? Color.green.opacity(0.18)
                            : store.accentColor
                    )
                    .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                    .overlay {
                        if set.isCompleted {
                            RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous)
                                .strokeBorder(Color.green.opacity(0.5), lineWidth: 1)
                        }
                    }
                }
                .buttonStyle(.plain)
            } else {
                // Quick workout with no exercises yet — 1 tap to add first lift
                Spacer()
                VStack(spacing: 8) {
                    Text(store.activeWorkout?.title ?? "Workout")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WatchDesign.textPrimary)

                    Text("Add your first lift")
                        .font(.system(size: 12))
                        .foregroundStyle(WatchDesign.textSecondary)

                    Button {
                        showExercisePicker = true
                    } label: {
                        Label("Add Exercise", systemImage: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(store.onAccentColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(store.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .focusable(true)
        .digitalCrownRotation(
            detent: Binding(
                get: { activeField == .weight ? crownWeight : crownReps },
                set: { newValue in
                    guard let set = store.selectedSet else { return }
                    if activeField == .weight {
                        crownWeight = newValue
                        store.updateWeight(for: set.id, weight: newValue)
                    } else {
                        crownReps = newValue
                        store.updateReps(for: set.id, reps: Int(newValue.rounded()))
                    }
                }
            ),
            from: 0,
            through: activeField == .weight ? 1500 : 200,
            by: activeField == .weight ? weightStep : 1,
            sensitivity: .medium,
            isContinuous: false,
            isHapticFeedbackEnabled: true
        )
    }

    private var compactHUD: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 6) {
                if let hr = healthManager.heartRate {
                    HStack(spacing: 2) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.red)
                        Text("\(Int(hr.rounded()))")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(WatchDesign.textPrimary)
                    }
                }

                if let startedAt = store.activeWorkout?.startedAt {
                    Text(WatchDesign.formatDuration(context.date.timeIntervalSince(startedAt)))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(WatchDesign.textSecondary)
                }

                Spacer(minLength: 2)

                if !store.isRestTimerOverlayPresented, let timer = store.restTimer, timer.endDate > context.date {
                    let remaining = max(0, min(timer.totalDuration, timer.endDate.timeIntervalSince(context.date)))
                    let displaySecs = max(0, Int(ceil(max(0, remaining - 0.05))))
                    Button {
                        store.isRestTimerOverlayPresented = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "timer")
                                .font(.system(size: 9, weight: .bold))
                            Text(WatchDesign.formatRestCountdown(TimeInterval(displaySecs)))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .contentTransition(.identity)
                        }
                        .foregroundStyle(store.onAccentColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(store.accentColor)
                        .clipShape(Capsule())
                        .fixedSize()
                    }
                    .buttonStyle(.plain)
                } else if let set = store.selectedSet,
                          store.entitlements.canUseEffortTracking,
                          store.effectiveIntensityModeRaw != "none" {
                    effortPillButton(for: set)
                        .fixedSize()
                } else if let workout = store.activeWorkout, workout.totalSetCount > 0 {
                    Text("\(workout.completedSetCount)/\(workout.totalSetCount)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(store.accentColor)
                        .fixedSize()
                }
            }
        }
    }

    private func weightTile(set: WatchSetSnapshot) -> some View {
        let isFocused = activeField == .weight
        return Button {
            if isFocused {
                keypadField = .weight
            } else {
                activeField = .weight
                syncCrownValuesFromSelectedSet()
            }
        } label: {
            VStack(spacing: 1) {
                HStack(spacing: 3) {
                    Text(store.preferences.weightUnitLabel.uppercased())
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    if isFocused {
                        Image(systemName: "number")
                            .font(.system(size: 7, weight: .bold))
                    }
                }
                .foregroundStyle(isFocused ? store.accentColor : WatchDesign.textTertiary)
                Text(WatchDesign.formatWeight(set.weight))
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(WatchDesign.textPrimary)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(isFocused ? WatchDesign.elevatedSurface : WatchDesign.surface)
            .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous)
                    .strokeBorder(isFocused ? store.accentColor : WatchDesign.border, lineWidth: isFocused ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func repsTile(set: WatchSetSnapshot) -> some View {
        let isFocused = activeField == .reps
        return Button {
            if isFocused {
                keypadField = .reps
            } else {
                activeField = .reps
                syncCrownValuesFromSelectedSet()
            }
        } label: {
            VStack(spacing: 1) {
                HStack(spacing: 3) {
                    Text("REPS")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    if isFocused {
                        Image(systemName: "number")
                            .font(.system(size: 7, weight: .bold))
                    }
                }
                .foregroundStyle(isFocused ? store.accentColor : WatchDesign.textTertiary)
                Text("\(set.reps)")
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(WatchDesign.textPrimary)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(isFocused ? WatchDesign.elevatedSurface : WatchDesign.surface)
            .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous)
                    .strokeBorder(isFocused ? store.accentColor : WatchDesign.border, lineWidth: isFocused ? 1.5 : 1)
            }
        }
        .buttonStyle(.plain)
    }

    private func stepButton(systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(WatchDesign.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(WatchDesign.elevatedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(WatchDesign.border, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func effortPillButton(for set: WatchSetSnapshot) -> some View {
        let label = store.effectiveIntensityModeRaw.uppercased()
        let valueText: String
        if let val = set.intensityValue {
            valueText = val == val.rounded() ? "\(Int(val))" : String(format: "%.1f", val)
        } else {
            valueText = "–"
        }

        return Button {
            showEffortSheet = true
        } label: {
            Text("\(label)\(valueText == "–" ? "" : " \(valueText)")")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(store.accentColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(store.accentColor.opacity(0.16))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Page: Exercises & Sets Overview

    private var exercisesPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("EXERCISES")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(WatchDesign.textTertiary)
                    .padding(.horizontal, 4)

                if let workout = store.activeWorkout {
                    ForEach(workout.exerciseGroups) { group in
                        let isCurrent = group.exerciseName == store.currentExerciseGroup?.exerciseName
                        Button {
                            store.selectExerciseGroup(group)
                            selectedPage = .logger
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(group.isAllCompleted ? Color.green : (isCurrent ? store.accentColor : WatchDesign.border))
                                    .frame(width: 7, height: 7)

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(group.exerciseName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(WatchDesign.textPrimary)
                                        .lineLimit(1)

                                    Text("\(group.completedCount)/\(group.sets.count) sets")
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundStyle(WatchDesign.textSecondary)
                                }

                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(isCurrent ? WatchDesign.elevatedSurface : WatchDesign.surface)
                            .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous)
                                    .strokeBorder(isCurrent ? store.accentColor : WatchDesign.border, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                if store.currentExerciseGroup != nil {
                    HStack(spacing: 6) {
                        Button {
                            showSetManager = true
                        } label: {
                            Label("Sets", systemImage: "list.bullet")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WatchDesign.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(WatchDesign.elevatedSurface)
                                .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button {
                            store.addSetToCurrentExercise()
                            selectedPage = .logger
                        } label: {
                            Label("Add Set", systemImage: "plus")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WatchDesign.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(WatchDesign.elevatedSurface)
                                .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    showExercisePicker = true
                } label: {
                    Label("Add Exercise", systemImage: "dumbbell.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(store.onAccentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(store.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 10)
        }
    }

    // MARK: - Left Page: Session Controls & Live HealthKit Metrics

    private var controlsPage: some View {
        ScrollView {
            VStack(spacing: 8) {
                if let workout = store.activeWorkout {
                    Text(workout.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WatchDesign.textPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 2)

                    // Compact 2x2 metrics grid
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            metricBox(
                                label: "TIME",
                                value: WatchDesign.formatDuration(context.date.timeIntervalSince(workout.startedAt)),
                                tint: WatchDesign.textPrimary
                            )
                            metricBox(
                                label: "SETS",
                                value: "\(workout.completedSetCount)/\(workout.totalSetCount)",
                                tint: store.accentColor
                            )
                            metricBox(
                                label: "BPM",
                                value: healthManager.heartRate.map { "\(Int($0.rounded()))" } ?? "--",
                                tint: .red
                            )
                            metricBox(
                                label: "KCAL",
                                value: "\(Int(healthManager.activeCalories.rounded()))",
                                tint: .orange
                            )
                        }
                    }
                }

                // Finish Workout
                Button {
                    guard !isFinishing else { return }
                    isFinishing = true
                    Task {
                        await store.finishWorkout()
                        isFinishing = false
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "flag.checkered")
                            .font(.system(size: 13, weight: .bold))
                        Text(isFinishing ? "Saving..." : "Finish")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.green)
                    .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isFinishing)

                // Rest Timer manual trigger
                Button {
                    if store.restTimer?.isRunning == true {
                        store.isRestTimerOverlayPresented = true
                    } else {
                        store.startRestTimer(
                            exerciseName: store.currentExerciseGroup?.exerciseName ?? "Rest"
                        )
                    }
                    selectedPage = .logger
                } label: {
                    Label(
                        store.restTimer?.isRunning == true ? "Show Rest" : "Rest Timer",
                        systemImage: "timer"
                    )
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WatchDesign.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(WatchDesign.elevatedSurface)
                    .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                }
                .buttonStyle(.plain)

                // Discard
                Button {
                    showDiscardConfirm = true
                } label: {
                    Text("Discard")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.red.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 10)
        }
    }

    private func metricBox(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(WatchDesign.textTertiary)
            Text(value)
                .font(.system(size: 14, weight: .bold, design: .monospaced))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(WatchDesign.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(WatchDesign.border, lineWidth: 1)
        }
    }

    private func syncCrownValuesFromSelectedSet() {
        guard let set = store.selectedSet else { return }
        crownWeight = set.weight
        crownReps = Double(set.reps)
    }
}

// MARK: - Pro RPE / RIR Picker Sheet

private struct WatchEffortPickerSheet: View {
    let modeRaw: String
    let currentValue: Double?
    let accentColor: Color
    let onSelect: (Double?) -> Void

    private var values: [Double] {
        if modeRaw == "rpe" {
            return stride(from: 5.0, through: 10.0, by: 0.5).map { $0 }
        } else {
            return (0...6).map(Double.init)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Text(modeRaw.uppercased())
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WatchDesign.textSecondary)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(values, id: \.self) { val in
                        let selected = currentValue == val
                        Button {
                            onSelect(val)
                        } label: {
                            Text(val == val.rounded() ? "\(Int(val))" : String(format: "%.1f", val))
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(selected ? .black : WatchDesign.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 32)
                                .background(selected ? accentColor : WatchDesign.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if currentValue != nil {
                    Button("Clear", role: .destructive) {
                        onSelect(nil)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 6)
        }
    }
}
