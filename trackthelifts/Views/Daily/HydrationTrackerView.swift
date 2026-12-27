//
//  HydrationTrackerView.swift
//  TrackTheLifts
//

import SwiftUI
import SwiftData
import Charts

struct HydrationTrackerView: View {
    @Environment(\.modelContext) private var modelContext

    @Query(
        filter: #Predicate<WaterEntry> { !$0.isDeleted },
        sort: \WaterEntry.date,
        order: .reverse
    )
    private var entries: [WaterEntry]

    private var dailyPreferences = DailyTrackerPreferences.shared

    @State private var showingCustomSheet = false
    @State private var showNotificationDeniedAlert = false
    @State private var goalCelebration: HydrationGoalCelebration?

    private var unit: WaterUnit { dailyPreferences.waterUnit }

    private var todayKey: String { DateKey.string(from: Date()) }

    private var todayEntries: [WaterEntry] {
        entries.filter { $0.dayKey == todayKey }
    }

    private var todayTotalML: Double {
        todayEntries.reduce(0) { $0 + $1.amountML }
    }

    private var progress: Double {
        guard dailyPreferences.dailyWaterGoalML > 0 else { return 0 }
        return min(todayTotalML / dailyPreferences.dailyWaterGoalML, 1.0)
    }

    private var goalStreak: Int {
        let grouped = Dictionary(grouping: entries, by: \.dayKey)
        let metDays = Set(grouped.compactMap { key, list -> String? in
            let total = list.reduce(0.0) { $0 + $1.amountML }
            return total >= dailyPreferences.dailyWaterGoalML ? key : nil
        })
        return StreakCalculator.currentStreak(completedDayKeys: metDays)
    }

    private var sevenDayData: [(date: Date, totalML: Double)] {
        let days = DateKey.lastNDays(7)
        let grouped = Dictionary(grouping: entries, by: \.dayKey)
        return days.map { day in
            let key = DateKey.string(from: day)
            let total = (grouped[key] ?? []).reduce(0.0) { $0 + $1.amountML }
            return (day, total)
        }
    }

    private var sevenDayAverageML: Double {
        let totals = sevenDayData.map(\.totalML)
        guard !totals.isEmpty else { return 0 }
        return totals.reduce(0, +) / Double(totals.count)
    }

    private var waterTint: Color { ProFeature.hydrationTracking.iconColor }

    var body: some View {
        ZStack {
            Color.appCanvas.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    heroHydrationCard
                    quickAddCard
                    weeklyHydrationChartCard
                    todayLogCard
                    goalAndRemindersCard
                }
                .padding(20)
                .padding(.bottom, 12)
            }
        }
        .navigationTitle("Hydration")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.impact(.light)
                    showingCustomSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.appAccent)
                }
                .accessibilityLabel("Log Custom Water Amount")
            }
        }
        .sheet(isPresented: $showingCustomSheet) {
            CustomWaterSheet { amountML, label in
                addWater(amountML: amountML, label: label, source: .custom)
            }
        }
        .alert("Notifications Disabled", isPresented: $showNotificationDeniedAlert) {
            Button("OK") { }
        } message: {
            Text("Enable notifications for ForgeLyte Lift in iOS Settings to receive hydration reminders.")
        }
        .fullScreenCover(item: $goalCelebration) { celebration in
            HydrationGoalCelebrationView(celebration: celebration) {
                goalCelebration = nil
            }
            .preferredColorScheme(.dark)
        }
    }

    // MARK: - Hero Ring

    private var heroHydrationCard: some View {
        VStack(spacing: 18) {
            ZStack {
                HydrationProgressRing(
                    progress: progress,
                    lineWidth: 14,
                    tint: waterTint
                )
                .frame(width: 168, height: 168)

                VStack(spacing: 4) {
                    Image(systemName: "drop.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(waterTint)

                    Text(unit.format(todayTotalML))
                        .font(.system(size: 26, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(.appTextPrimary)

                    Text("of \(unit.format(dailyPreferences.dailyWaterGoalML))")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundColor(.appTextSecondary)
                }
            }

            HStack(spacing: 10) {
                statTile(
                    title: "REMAINING",
                    value: todayTotalML >= dailyPreferences.dailyWaterGoalML
                        ? "Goal Met"
                        : unit.format(dailyPreferences.dailyWaterGoalML - todayTotalML),
                    tint: waterTint
                )
                statTile(
                    title: "7-DAY AVG",
                    value: unit.format(sevenDayAverageML),
                    tint: .appTextPrimary
                )
                statTile(
                    title: "STREAK",
                    value: "\(goalStreak)d",
                    tint: goalStreak > 0 ? Color(red: 0.30, green: 0.72, blue: 0.40) : .appTextSecondary
                )
            }
        }
        .appCard()
    }

    private func statTile(title: String, value: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundColor(.appTextTertiary)
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .monospacedDigit()
                .foregroundColor(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(Color.appElevatedSurface)
        .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                .strokeBorder(Color.appBorder, lineWidth: 1)
        }
    }

    // MARK: - Quick Pour

    private var quickAddCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Quick Pour")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                    Text("One tap to log a drink")
                        .font(.system(size: 12))
                        .foregroundColor(.appTextSecondary)
                }
                Spacer()
                if todayTotalML > 0 {
                    Button {
                        subtractWater(amountML: unit.quickSubtractPreset.amountML)
                    } label: {
                        Text(unit.quickSubtractPreset.label)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundColor(.appTextSecondary)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 9)
                            .background(Color.appElevatedSurface)
                            .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                                    .strokeBorder(Color.appBorder, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Subtract \(unit.quickSubtractPreset.label)")
                }
                Button {
                    showingCustomSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Custom")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.appAccent)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                ForEach(unit.quickPresets, id: \.label) { preset in
                    Button {
                        addWater(amountML: preset.amountML, label: preset.label)
                    } label: {
                        VStack(spacing: 7) {
                            Image(systemName: preset.icon)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundColor(waterTint)
                            Text(preset.label)
                                .font(.system(size: 13, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.appTextPrimary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Color.appElevatedSurface)
                        .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                                .strokeBorder(Color.appBorder, lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .appCard()
    }

    // MARK: - 7-Day Chart

    private var weeklyHydrationChartCard: some View {
        let goalConverted = unit.fromML(dailyPreferences.dailyWaterGoalML)

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Last 7 Days")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
                Text("Daily intake vs \(unit.format(dailyPreferences.dailyWaterGoalML)) goal")
                    .font(.system(size: 12))
                    .foregroundColor(.appTextSecondary)
            }

            Chart {
                ForEach(sevenDayData, id: \.date) { item in
                    let value = unit.fromML(item.totalML)
                    let met = item.totalML >= dailyPreferences.dailyWaterGoalML
                    BarMark(
                        x: .value("Day", item.date, unit: .day),
                        y: .value("Intake", value)
                    )
                    .cornerRadius(5)
                    .foregroundStyle(met ? waterTint : waterTint.opacity(0.36))
                }

                RuleMark(y: .value("Goal", goalConverted))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(Color.appAccent.opacity(0.85))
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                        .font(.caption2)
                        .foregroundStyle(Color.appTextTertiary)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                        .foregroundStyle(Color.appBorder)
                    AxisValueLabel()
                        .font(.caption2)
                        .foregroundStyle(Color.appTextTertiary)
                }
            }
            .frame(height: 165)
        }
        .appCard()
    }

    // MARK: - Today's Log

    private var todayLogCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Today's Log")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
                Text(todayEntries.isEmpty ? "No drinks logged yet" : "\(todayEntries.count) \(todayEntries.count == 1 ? "entry" : "entries")")
                    .font(.system(size: 12))
                    .foregroundColor(.appTextSecondary)
            }

            if todayEntries.isEmpty {
                Text("Tap a quick pour button above to start tracking your hydration.")
                    .font(.system(size: 13))
                    .foregroundColor(.appTextSecondary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(todayEntries.enumerated()), id: \.element.id) { index, entry in
                        HStack(spacing: 12) {
                            IconTile(color: waterTint, size: 30) {
                                Image(systemName: "drop.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.appTextPrimary)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.label)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.appTextPrimary)
                                Text(entry.date, style: .time)
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                    .foregroundColor(.appTextTertiary)
                            }

                            Spacer()

                            Text(unit.format(entry.amountML))
                                .font(.system(size: 14, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.appTextPrimary)

                            Button {
                                deleteEntry(entry)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12))
                                    .foregroundColor(.appTextTertiary)
                                    .frame(width: 38, height: 38)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete water entry")
                        }
                        .padding(.vertical, 8)

                        if index < todayEntries.count - 1 {
                            Divider()
                                .overlay(Color.appBorder)
                                .padding(.leading, 42)
                        }
                    }
                }
            }
        }
        .appCard()
    }

    // MARK: - Goal, Unit & Reminders

    private var goalAndRemindersCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("GOAL & REMINDERS")
                .font(.appUtility)
                .tracking(1.1)
                .foregroundColor(.appTextSecondary)

            HStack {
                Text("Water Unit")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.appTextPrimary)
                Spacer()
                Picker("Water Unit", selection: Binding(
                    get: { dailyPreferences.waterUnit },
                    set: { dailyPreferences.waterUnit = $0 }
                )) {
                    ForEach(WaterUnit.allCases) { item in
                        Text(item.symbol).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }

            Divider().overlay(Color.appBorder)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Daily Goal")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.appTextPrimary)
                    Text(unit.format(dailyPreferences.dailyWaterGoalML))
                        .font(.appUtility)
                        .foregroundColor(.appTextSecondary)
                }

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        adjustGoal(deltaML: unit == .ml ? -250 : -8 * WaterUnit.mlPerFluidOunce)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.appTextPrimary)
                            .frame(width: 34, height: 34)
                            .background(Color.appElevatedSurface)
                            .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                                    .strokeBorder(Color.appBorder, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)

                    Button {
                        adjustGoal(deltaML: unit == .ml ? 250 : 8 * WaterUnit.mlPerFluidOunce)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.appTextPrimary)
                            .frame(width: 34, height: 34)
                            .background(Color.appElevatedSurface)
                            .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                                    .strokeBorder(Color.appBorder, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().overlay(Color.appBorder)

            Toggle(isOn: waterRemindersBinding) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hydration Reminders")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.appTextPrimary)
                    Text("Daily check-ins at 10 AM, 2 PM, and 6 PM")
                        .font(.system(size: 11))
                        .foregroundColor(.appTextSecondary)
                }
            }
            .tint(.appToggleTint)
        }
        .appCard()
    }

    // MARK: - Actions

    private var waterRemindersBinding: Binding<Bool> {
        Binding(
            get: { dailyPreferences.waterRemindersEnabled },
            set: { newValue in
                if newValue {
                    Task {
                        let granted = await NotificationService.shared.syncWaterReminders(enabled: true)
                        await MainActor.run {
                            if granted {
                                dailyPreferences.waterRemindersEnabled = true
                                AnalyticsService.track(.hydrationRemindersToggled(enabled: true))
                            } else {
                                dailyPreferences.waterRemindersEnabled = false
                                showNotificationDeniedAlert = true
                            }
                        }
                    }
                } else {
                    dailyPreferences.waterRemindersEnabled = false
                    AnalyticsService.track(.hydrationRemindersToggled(enabled: false))
                    Task {
                        await NotificationService.shared.syncWaterReminders(enabled: false)
                    }
                }
            }
        )
    }

    private func adjustGoal(deltaML: Double) {
        Haptics.selection()
        let updated = min(max(dailyPreferences.dailyWaterGoalML + deltaML, 500), 8000)
        dailyPreferences.dailyWaterGoalML = updated
    }

    private func addWater(
        amountML: Double,
        label: String,
        source: HydrationAnalyticsSource = .quickPour
    ) {
        let wasComplete = todayTotalML >= dailyPreferences.dailyWaterGoalML
        let reachedGoalNow = !wasComplete && (todayTotalML + amountML) >= dailyPreferences.dailyWaterGoalML
        let entry = WaterEntry(date: Date(), amountML: amountML, label: label)
        modelContext.insert(entry)
        try? modelContext.save()
        WatchConnectivityManager.shared.syncToWatch()

        AnalyticsService.track(
            .hydrationLogged(source: source, surface: .trackerDetail, goalReached: reachedGoalNow)
        )

        if reachedGoalNow {
            Haptics.success()
            let newTotal = todayTotalML + amountML
            withAnimation(.easeOut(duration: 0.22)) {
                goalCelebration = HydrationGoalCelebration(
                    totalFormatted: unit.format(newTotal),
                    goalFormatted: unit.format(dailyPreferences.dailyWaterGoalML)
                )
            }
        } else {
            Haptics.impact(.light)
        }
    }

    private func subtractWater(amountML: Double) {
        if WaterEntry.removeWater(amountML: amountML, in: modelContext) {
            Haptics.impact(.light)
            WatchConnectivityManager.shared.syncToWatch()
        }
    }

    private func deleteEntry(_ entry: WaterEntry) {
        Haptics.impact(.light)
        modelContext.delete(entry)
        try? modelContext.save()
        WatchConnectivityManager.shared.syncToWatch()
    }
}
