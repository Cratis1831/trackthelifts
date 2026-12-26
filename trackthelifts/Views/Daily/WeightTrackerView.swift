//
//  WeightTrackerView.swift
//  TrackTheLifts
//

import SwiftUI
import SwiftData
import Charts

struct WeightTrackerView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var revenueCatService: RevenueCatService

    @Query(
        filter: #Predicate<BodyWeightEntry> { !$0.isDeleted },
        sort: \BodyWeightEntry.date,
        order: .reverse
    )
    private var entries: [BodyWeightEntry]

    private var weightUnitPreference = WeightUnitPreference.shared
    private var dailyPreferences = DailyTrackerPreferences.shared

    @State private var showingLogSheet = false
    @State private var editingEntry: BodyWeightEntry?
    @State private var isSyncingHealth = false
    @State private var syncStatusMessage: String?
    @State private var showNotificationDeniedAlert = false
    @State private var showHealthKitDeniedAlert = false

    private var report: WeightAnalyticsReport {
        WeightAnalytics.analyze(entries: entries)
    }

    private var todayEntry: BodyWeightEntry? {
        let todayKey = DateKey.string(from: Date())
        return entries.first { $0.dayKey == todayKey }
    }

    var body: some View {
        ZStack {
            Color.appCanvas.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    if entries.isEmpty {
                        EmptyStateView(
                            systemImage: "scalemass.fill",
                            title: "Track Daily Weight",
                            message: "Log weigh-ins manually or sync from Apple Health to track weekly averages and smooth out daily noise.",
                            actionTitle: "Log First Weigh-In",
                            action: { showingLogSheet = true }
                        )
                        .padding(.top, 8)
                    } else {
                        heroSummaryCard
                        WeightTrendChartCard(report: report, unit: weightUnitPreference.unit)
                        weeklyAveragesCard
                        dailyHistoryCard
                    }

                    syncAndRemindersCard
                }
                .padding(20)
                .padding(.bottom, 12)
            }
        }
        .navigationTitle("Body Weight")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.impact(.light)
                    showingLogSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.appAccent)
                }
                .accessibilityLabel("Log Weight")
            }
        }
        .sheet(isPresented: $showingLogSheet) {
            WeightEntrySheet(initialDate: Date(), existingEntry: todayEntry)
        }
        .sheet(item: $editingEntry) { entry in
            WeightEntrySheet(initialDate: entry.date, existingEntry: entry)
        }
        .alert("Notifications Disabled", isPresented: $showNotificationDeniedAlert) {
            Button("OK") { }
        } message: {
            Text("Enable notifications for ForgeLyte Lift in iOS Settings to receive daily weigh-in reminders.")
        }
        .alert("Apple Health Access Off", isPresented: $showHealthKitDeniedAlert) {
            Button("OK") { }
        } message: {
            Text("Enable Health access for ForgeLyte Lift in iOS Settings to sync body weight with Apple Health.")
        }
        .task {
            if dailyPreferences.healthKitWeightSyncEnabled {
                await syncFromAppleHealth(showFeedback: false)
            }
        }
    }

    // MARK: - Hero Summary

    private var heroSummaryCard: some View {
        let unit = weightUnitPreference.unit
        let currentWeek = report.currentWeekSummary ?? report.weeklySummaries.first

        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(report.currentWeekSummary != nil ? "THIS WEEK'S AVERAGE" : "LATEST WEEKLY AVERAGE")
                        .font(.appUtility)
                        .tracking(1.0)
                        .foregroundColor(.appTextTertiary)

                    if let avg = currentWeek?.averageKg {
                        Text(unit.formatBodyWeight(avg))
                            .font(.system(size: 34, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(.appTextPrimary)
                    }

                    if let currentWeek {
                        Text("\(currentWeek.dateRangeLabel) • \(currentWeek.entryCount)/7 days logged")
                            .font(.system(size: 12))
                            .foregroundColor(.appTextSecondary)
                    }
                }

                Spacer()

                if let delta = currentWeek?.deltaFromPreviousWeekKg {
                    AppStatusBadge(
                        text: unit.formatBodyWeightDelta(delta),
                        color: ProFeature.weightTracking.iconColor
                    )
                }
            }

            HStack(spacing: 10) {
                metricTile(
                    title: "LATEST",
                    value: report.latestEntry.map { unit.formatBodyWeight($0.weightKg) } ?? "—",
                    tint: .appTextPrimary
                )
                metricTile(
                    title: "7-DAY AVG",
                    value: report.rollingSevenDayAverageKg.map { unit.formatBodyWeight($0) } ?? "—",
                    tint: ProFeature.weightTracking.iconColor
                )
                metricTile(
                    title: "PREV WEEK",
                    value: report.previousWeekSummary.map { unit.formatBodyWeight($0.averageKg) } ?? "—",
                    tint: .appTextSecondary
                )
            }
        }
        .appCard()
    }

    private func metricTile(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundColor(.appTextTertiary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .monospacedDigit()
                .foregroundColor(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.appElevatedSurface)
        .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                .strokeBorder(Color.appBorder, lineWidth: 1)
        }
    }

    // MARK: - Weekly Averages

    private var weeklyAveragesCard: some View {
        let unit = weightUnitPreference.unit

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Weekly Averages")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
                Text("Monday – Sunday averages smooth out daily fluctuations")
                    .font(.system(size: 12))
                    .foregroundColor(.appTextSecondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(report.weeklySummaries.prefix(12).enumerated()), id: \.element.id) { index, week in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(week.dateRangeLabel)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.appTextPrimary)

                                if index == 0 && report.currentWeekSummary?.id == week.id {
                                    AppStatusBadge(text: "Current", color: ProFeature.weightTracking.iconColor)
                                }
                            }

                            Text("\(week.entryCount) \(week.entryCount == 1 ? "weigh-in" : "weigh-ins") • Range \(unit.formatBodyWeight(week.minKg, includeUnit: false))–\(unit.formatBodyWeight(week.maxKg))")
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundColor(.appTextSecondary)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 3) {
                            Text(unit.formatBodyWeight(week.averageKg))
                                .font(.system(size: 15, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.appTextPrimary)

                            if let delta = week.deltaFromPreviousWeekKg {
                                Text(unit.formatBodyWeightDelta(delta))
                                    .font(.appUtility)
                                    .foregroundColor(.appTextSecondary)
                            } else {
                                Text("Baseline")
                                    .font(.system(size: 11))
                                    .foregroundColor(.appTextTertiary)
                            }
                        }
                    }
                    .padding(.vertical, 10)

                    if index < min(report.weeklySummaries.count, 12) - 1 {
                        Divider().overlay(Color.appBorder)
                    }
                }
            }
        }
        .appCard()
    }

    // MARK: - Daily History

    private var dailyHistoryCard: some View {
        let unit = weightUnitPreference.unit

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Daily Weigh-Ins")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                    Text("Tap any entry to edit")
                        .font(.system(size: 12))
                        .foregroundColor(.appTextSecondary)
                }
                Spacer()
                Button {
                    Haptics.impact(.light)
                    showingLogSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                        Text("Log")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.appAccent)
                    .padding(.vertical, 8)
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 0) {
                ForEach(Array(entries.prefix(21).enumerated()), id: \.element.id) { index, entry in
                    Button {
                        editingEntry = entry
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(entry.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(.appTextPrimary)

                                    if entry.source == .appleHealth {
                                        Image(systemName: "heart.fill")
                                            .font(.system(size: 10))
                                            .foregroundColor(Color(red: 1.00, green: 0.27, blue: 0.35))
                                            .accessibilityLabel("Synced from Apple Health")
                                    }
                                }

                                if !entry.note.isEmpty {
                                    Text(entry.note)
                                        .font(.system(size: 12))
                                        .foregroundColor(.appTextSecondary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer()

                            Text(unit.formatBodyWeight(entry.weightKg))
                                .font(.system(size: 14, weight: .bold))
                                .monospacedDigit()
                                .foregroundColor(.appTextPrimary)

                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.appTextTertiary)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            editingEntry = entry
                        } label: {
                            Label("Edit Entry", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            deleteEntry(entry)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }

                    if index < min(entries.count, 21) - 1 {
                        Divider().overlay(Color.appBorder)
                    }
                }
            }
        }
        .appCard()
    }

    // MARK: - Apple Health Sync & Reminders

    private var syncAndRemindersCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("SYNC & REMINDERS")
                .font(.appUtility)
                .tracking(1.1)
                .foregroundColor(.appTextSecondary)

            if HealthKitWeightService.shared.isHealthDataAvailable {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: healthSyncBinding) {
                        HStack(spacing: 12) {
                            IconTile(color: Color(red: 1.00, green: 0.27, blue: 0.35), size: 30) {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.appTextPrimary)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Apple Health Sync")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.appTextPrimary)
                                Text("Import scale readings & save manual weigh-ins")
                                    .font(.system(size: 11))
                                    .foregroundColor(.appTextSecondary)
                            }
                        }
                    }
                    .tint(.appToggleTint)

                    if dailyPreferences.healthKitWeightSyncEnabled {
                        HStack(spacing: 10) {
                            if let status = syncStatusMessage {
                                Text(status)
                                    .font(.system(size: 12))
                                    .foregroundColor(.appTextSecondary)
                            } else if let lastSync = dailyPreferences.lastHealthKitWeightSyncDate {
                                Text("Last synced \(lastSync.formatted(.relative(presentation: .named)))")
                                    .font(.system(size: 12))
                                    .foregroundColor(.appTextSecondary)
                            }

                            Spacer()

                            Button {
                                Task {
                                    await syncFromAppleHealth(showFeedback: true)
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    if isSyncingHealth {
                                        ProgressView()
                                            .scaleEffect(0.75)
                                            .tint(.appAccent)
                                    } else {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                            .font(.system(size: 11, weight: .semibold))
                                    }
                                    Text("Sync Now")
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundColor(.appAccent)
                                .padding(.vertical, 8)
                                .padding(.horizontal, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isSyncingHealth)
                        }
                    }
                }

                Divider().overlay(Color.appBorder)
            }

            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: weightReminderBinding) {
                    HStack(spacing: 12) {
                        IconTile(color: ProFeature.weightTracking.iconColor, size: 30) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.appTextPrimary)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Daily Weigh-In Reminder")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(.appTextPrimary)
                            Text("Optional morning nudge to step on the scale")
                                .font(.system(size: 11))
                                .foregroundColor(.appTextSecondary)
                        }
                    }
                }
                .tint(.appToggleTint)

                if dailyPreferences.weightReminderEnabled {
                    DatePicker(
                        "Reminder Time",
                        selection: weightReminderTimeBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .tint(.appAccent)
                    .foregroundColor(.appTextPrimary)
                }
            }
        }
        .appCard()
    }

    // MARK: - Bindings & Actions

    private var healthSyncBinding: Binding<Bool> {
        Binding(
            get: { dailyPreferences.healthKitWeightSyncEnabled },
            set: { newValue in
                if newValue {
                    Task {
                        let granted = await HealthKitWeightService.shared.enableSync()
                        if granted {
                            AnalyticsService.track(.bodyWeightHealthSyncToggled(enabled: true))
                            await syncFromAppleHealth(showFeedback: true)
                        } else {
                            await MainActor.run {
                                showHealthKitDeniedAlert = true
                            }
                        }
                    }
                } else {
                    HealthKitWeightService.shared.disableSync()
                    AnalyticsService.track(.bodyWeightHealthSyncToggled(enabled: false))
                    syncStatusMessage = nil
                }
            }
        )
    }

    private var weightReminderBinding: Binding<Bool> {
        Binding(
            get: { dailyPreferences.weightReminderEnabled },
            set: { newValue in
                if newValue {
                    Task {
                        let granted = await NotificationService.shared.syncWeightReminder(
                            enabled: true,
                            hour: dailyPreferences.weightReminderHour,
                            minute: dailyPreferences.weightReminderMinute
                        )
                        await MainActor.run {
                            if granted {
                                dailyPreferences.weightReminderEnabled = true
                                AnalyticsService.track(.bodyWeightReminderToggled(enabled: true))
                            } else {
                                dailyPreferences.weightReminderEnabled = false
                                showNotificationDeniedAlert = true
                            }
                        }
                    }
                } else {
                    dailyPreferences.weightReminderEnabled = false
                    AnalyticsService.track(.bodyWeightReminderToggled(enabled: false))
                    Task {
                        await NotificationService.shared.syncWeightReminder(
                            enabled: false,
                            hour: dailyPreferences.weightReminderHour,
                            minute: dailyPreferences.weightReminderMinute
                        )
                    }
                }
            }
        )
    }

    private var weightReminderTimeBinding: Binding<Date> {
        Binding(
            get: { dailyPreferences.weightReminderTime },
            set: { newDate in
                let components = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                dailyPreferences.weightReminderHour = components.hour ?? 7
                dailyPreferences.weightReminderMinute = components.minute ?? 30
                if dailyPreferences.weightReminderEnabled {
                    Task {
                        await NotificationService.shared.syncWeightReminder(
                            enabled: true,
                            hour: dailyPreferences.weightReminderHour,
                            minute: dailyPreferences.weightReminderMinute
                        )
                    }
                }
            }
        )
    }

    private func syncFromAppleHealth(showFeedback: Bool) async {
        guard !isSyncingHealth else { return }
        isSyncingHealth = true
        defer { isSyncingHealth = false }

        let count = await HealthKitWeightService.shared.syncFromAppleHealth(
            in: modelContext,
            hasProAccess: revenueCatService.canAccess(.weightTracking)
        )
        if count > 0 {
            AnalyticsService.track(.bodyWeightHealthSynced(importedCount: count))
        }
        if showFeedback {
            syncStatusMessage = count == 0
                ? "Up to date with Apple Health"
                : "Imported \(count) \(count == 1 ? "weigh-in" : "weigh-ins") from Apple Health"
            Haptics.impact(.light)
        }
    }

    private func deleteEntry(_ entry: BodyWeightEntry) {
        Haptics.impact(.light)
        let sampleUUID = entry.source == .manual ? entry.healthKitSampleUUID : nil
        modelContext.delete(entry)
        try? modelContext.save()

        if let sampleUUID {
            Task {
                await HealthKitWeightService.shared.deleteSampleIfOwned(uuid: sampleUUID)
            }
        }
    }
}

// MARK: - Weight Trend Chart Card

private enum WeightChartRange: String, CaseIterable, Identifiable {
    case fourWeeks = "4W"
    case twelveWeeks = "12W"
    case all = "All"

    var id: String { rawValue }

    var dayWindow: Int? {
        switch self {
        case .fourWeeks: return 28
        case .twelveWeeks: return 84
        case .all: return nil
        }
    }
}

private struct WeightTrendChartCard: View {
    let report: WeightAnalyticsReport
    let unit: WeightUnit

    @State private var range: WeightChartRange = .fourWeeks

    private var filteredDaily: [DailyWeightPoint] {
        guard let days = range.dayWindow else { return report.dailyPoints }
        let cutoff = DateKey.addingDays(-days, to: Date())
        return report.dailyPoints.filter { $0.date >= cutoff }
    }

    private var filteredWeekly: [WeeklyWeightSummary] {
        let chronological = report.weeklySummariesChronological
        guard let days = range.dayWindow else { return chronological }
        let cutoff = DateKey.addingDays(-days, to: Date())
        return chronological.filter { $0.weekEnd >= cutoff }
    }

    private var xAxisDomain: ClosedRange<Date> {
        let allDates = filteredDaily.map(\.date) + filteredWeekly.map { $0.weekStart.addingTimeInterval(3 * 86400) }
        guard let minDate = allDates.min(), let maxDate = allDates.max() else {
            let now = DateKey.startOfDay(for: Date())
            return DateKey.addingDays(-6, to: now)...now
        }
        let spanDays = Calendar.current.dateComponents([.day], from: minDate, to: maxDate).day ?? 0
        if spanDays < 5 {
            let end = DateKey.addingDays(1, to: maxDate)
            let start = DateKey.addingDays(-5, to: maxDate)
            return start...end
        }
        let padSeconds: TimeInterval = 12 * 3600
        return minDate.addingTimeInterval(-padSeconds)...maxDate.addingTimeInterval(padSeconds)
    }

    private var isShortDateSpan: Bool {
        let spanDays = Calendar.current.dateComponents([.day], from: xAxisDomain.lowerBound, to: xAxisDomain.upperBound).day ?? 0
        return spanDays <= 7
    }

    private var dailySeriesColor: Color {
        Color.appTextSecondary
    }

    private var yAxisDomain: ClosedRange<Double> {
        let values = filteredDaily.map { unit.bodyWeightFromKilograms($0.weightKg) }
            + filteredWeekly.map { unit.bodyWeightFromKilograms($0.averageKg) }
        guard let minVal = values.min(), let maxVal = values.max() else {
            return 0...100
        }
        let padding = max((maxVal - minVal) * 0.25, unit == .kilograms ? 0.8 : 1.5)
        return (minVal - padding)...(maxVal + padding)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Daily vs Weekly Avg")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                    HStack(spacing: 12) {
                        legendDot(color: dailySeriesColor, label: "Daily")
                        legendDot(color: .appAccent, label: "Weekly Avg")
                    }
                }

                Spacer()

                Picker("Range", selection: $range) {
                    ForEach(WeightChartRange.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 144)
            }

            Chart {
                ForEach(filteredDaily) { point in
                    let displayWeight = unit.bodyWeightFromKilograms(point.weightKg)
                    LineMark(
                        x: .value("Date", point.date),
                        y: .value("Daily", displayWeight),
                        series: .value("Series", "Daily")
                    )
                    .foregroundStyle(dailySeriesColor.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))

                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("Daily", displayWeight)
                    )
                    .symbolSize(26)
                    .foregroundStyle(dailySeriesColor)
                }

                ForEach(filteredWeekly) { week in
                    let midDate = week.weekStart.addingTimeInterval(3 * 86400)
                    let avgDisplay = unit.bodyWeightFromKilograms(week.averageKg)
                    LineMark(
                        x: .value("Week", midDate),
                        y: .value("Weekly Avg", avgDisplay),
                        series: .value("Series", "Weekly Average")
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.appAccent)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))

                    PointMark(
                        x: .value("Week", midDate),
                        y: .value("Weekly Avg", avgDisplay)
                    )
                    .symbolSize(50)
                    .foregroundStyle(Color.appAccent)
                }
            }
            .chartXScale(domain: xAxisDomain)
            .chartYScale(domain: yAxisDomain)
            .chartXAxis {
                if isShortDateSpan {
                    AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.appBorder)
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .font(.caption2)
                            .foregroundStyle(Color.appTextTertiary)
                    }
                } else {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                            .foregroundStyle(Color.appBorder)
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .font(.caption2)
                            .foregroundStyle(Color.appTextTertiary)
                    }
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
            .frame(height: 200)
        }
        .appCard()
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.appTextSecondary)
        }
    }
}
