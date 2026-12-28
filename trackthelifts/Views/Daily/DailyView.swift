//
//  DailyView.swift
//  TrackTheLifts
//

import SwiftUI
import SwiftData

struct DailyView: View {
    private enum Destination: Hashable {
        case supplements
        case weight
        case hydration
    }

    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var revenueCatService: RevenueCatService

    @Query(
        filter: #Predicate<Supplement> { !$0.isArchived && !$0.isDeleted },
        sort: \Supplement.sortOrder
    )
    private var supplements: [Supplement]

    @Query(
        filter: #Predicate<BodyWeightEntry> { !$0.isDeleted },
        sort: \BodyWeightEntry.date,
        order: .reverse
    )
    private var weightEntries: [BodyWeightEntry]

    @Query(
        filter: #Predicate<WaterEntry> { !$0.isDeleted },
        sort: \WaterEntry.date,
        order: .reverse
    )
    private var waterEntries: [WaterEntry]

    private var dailyPreferences = DailyTrackerPreferences.shared
    private var weightUnitPreference = WeightUnitPreference.shared

    @State private var selectedProFeature: ProFeature?
    @State private var showingQuickWeightSheet = false
    @State private var hydrationCelebration: HydrationGoalCelebration?

    private var todayKey: String { DateKey.string(from: Date()) }

    private var hasAnyDailyProAccess: Bool {
        revenueCatService.canAccess(.supplementTracking)
            || revenueCatService.canAccess(.weightTracking)
            || revenueCatService.canAccess(.hydrationTracking)
    }

    private var todayWaterML: Double {
        waterEntries
            .filter { $0.dayKey == todayKey }
            .reduce(0) { $0 + $1.amountML }
    }

    private var waterProgress: Double {
        guard dailyPreferences.dailyWaterGoalML > 0 else { return 0 }
        return min(todayWaterML / dailyPreferences.dailyWaterGoalML, 1.0)
    }

    private var supplementsTakenToday: Int {
        supplements.filter { $0.isTaken(on: todayKey) }.count
    }

    private var weightReport: WeightAnalyticsReport {
        WeightAnalytics.analyze(entries: weightEntries)
    }

    private var todayWeightEntry: BodyWeightEntry? {
        weightEntries.first { $0.dayKey == todayKey }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.appCanvas.ignoresSafeArea()
                PrecisionGridBackground()
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        headerSection

                        if hasAnyDailyProAccess {
                            proDashboardContent
                        } else {
                            lockedProShowcase
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 12)
                }
            }
            .navigationTitle("Daily")
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .supplements:
                    SupplementsTrackerView()
                case .weight:
                    WeightTrackerView()
                case .hydration:
                    HydrationTrackerView()
                }
            }
            .sheet(isPresented: $showingQuickWeightSheet) {
                WeightEntrySheet(
                    initialDate: Date(),
                    existingEntry: todayWeightEntry,
                    analyticsSurface: .dailyHub
                )
            }
            .task {
                await syncHealthKitWeightIfEnabled()
            }
            .onChange(of: revenueCatService.currentTier) { _, _ in
                Task {
                    await syncHealthKitWeightIfEnabled()
                }
            }
        }
        .proPaywall(feature: $selectedProFeature)
        .fullScreenCover(item: $hydrationCelebration) { celebration in
            HydrationGoalCelebrationView(celebration: celebration) {
                hydrationCelebration = nil
            }
            .preferredColorScheme(.dark)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased())
                    .font(.appUtility)
                    .tracking(1.1)
                    .foregroundColor(.appTextSecondary)
                Text(hasAnyDailyProAccess ? "Recovery & Daily Habits" : "Daily Pro Trackers")
                    .font(.appSectionTitle)
                    .foregroundColor(.appTextPrimary)
            }

            Spacer()

            if !hasAnyDailyProAccess {
                ProBadge()
            }
        }
    }

    // MARK: - Pro Dashboard

    private var proDashboardContent: some View {
        VStack(spacing: 16) {
            supplementsQuickCard
            weightQuickCard
            hydrationQuickCard
        }
    }

    private var supplementsQuickCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: Destination.supplements) {
                HStack(spacing: 12) {
                    IconTile(color: ProFeature.supplementTracking.iconColor, size: 34) {
                        Image(systemName: ProFeature.supplementTracking.systemImage)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.appTextPrimary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Supplements")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.appTextPrimary)
                        Text(
                            supplements.isEmpty
                                ? "Set up your daily stack & reminders"
                                : "\(supplementsTakenToday) of \(supplements.count) taken today"
                        )
                        .font(.system(size: 12))
                        .foregroundColor(.appTextSecondary)
                    }

                    Spacer(minLength: 8)

                    if !supplements.isEmpty && supplementsTakenToday == supplements.count {
                        AppStatusBadge(text: "Done", color: Color(red: 0.30, green: 0.72, blue: 0.40))
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.appTextSecondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !supplements.isEmpty {
                Divider()
                    .overlay(Color.appBorder)
                    .padding(.horizontal, 16)

                VStack(spacing: 8) {
                    ForEach(supplements.prefix(4)) { supplement in
                        let taken = supplement.isTaken(on: todayKey)
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                toggleSupplementToday(supplement)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: taken ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(taken ? supplement.accentColor : .appTextTertiary)

                                Text(supplement.name)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(taken ? .appTextSecondary : .appTextPrimary)
                                    .strikethrough(taken, color: .appTextTertiary)
                                    .lineLimit(1)

                                if !supplement.dosage.isEmpty {
                                    Text(supplement.dosage)
                                        .font(.appUtility)
                                        .foregroundColor(.appTextTertiary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                if supplement.reminderEnabled {
                                    HStack(spacing: 3) {
                                        Image(systemName: "bell.fill")
                                            .font(.system(size: 9))
                                        Text(supplement.formattedReminderTime)
                                            .font(.system(size: 11))
                                            .monospacedDigit()
                                    }
                                    .foregroundColor(.appTextTertiary)
                                }
                            }
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if supplements.count > 4 {
                        NavigationLink(value: Destination.supplements) {
                            HStack {
                                Text("View all \(supplements.count) supplements")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(.appAccent)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.appAccent)
                            }
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .appCard(padding: 0)
    }

    private var weightQuickCard: some View {
        let unit = weightUnitPreference.unit
        let currentWeek = weightReport.currentWeekSummary ?? weightReport.weeklySummaries.first

        return VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: Destination.weight) {
                HStack(spacing: 12) {
                    IconTile(color: ProFeature.weightTracking.iconColor, size: 34) {
                        Image(systemName: ProFeature.weightTracking.systemImage)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.appTextPrimary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Body Weight")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.appTextPrimary)
                        Text(
                            dailyPreferences.healthKitWeightSyncEnabled
                                ? "Manual + Apple Health sync"
                                : "Daily weigh-ins & weekly averages"
                        )
                        .font(.system(size: 12))
                        .foregroundColor(.appTextSecondary)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.appTextSecondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()
                .overlay(Color.appBorder)
                .padding(.horizontal, 16)

            HStack(alignment: .center, spacing: 12) {
                NavigationLink(value: Destination.weight) {
                    Group {
                        if let currentWeek {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(weightReport.currentWeekSummary != nil ? "WEEK AVG" : "LATEST AVG")
                                    .font(.appUtility)
                                    .foregroundColor(.appTextTertiary)

                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(unit.formatBodyWeight(currentWeek.averageKg))
                                        .font(.system(size: 24, weight: .bold))
                                        .monospacedDigit()
                                        .foregroundColor(.appTextPrimary)

                                    if let delta = currentWeek.deltaFromPreviousWeekKg {
                                        Text(unit.formatBodyWeightDelta(delta))
                                            .font(.appUtility)
                                            .foregroundColor(.appTextSecondary)
                                    }
                                }

                                if let latest = weightReport.latestEntry {
                                    Text("Latest: \(unit.formatBodyWeight(latest.weightKg)) • \(latest.date.formatted(.dateTime.month(.abbreviated).day()))")
                                        .font(.system(size: 12))
                                        .foregroundColor(.appTextSecondary)
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("No weigh-ins yet")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.appTextPrimary)
                                Text("Log manually or connect Apple Health")
                                    .font(.system(size: 12))
                                    .foregroundColor(.appTextSecondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.impact(.light)
                    showingQuickWeightSheet = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: todayWeightEntry == nil ? "plus" : "pencil")
                            .font(.system(size: 12, weight: .bold))
                        Text(todayWeightEntry == nil ? "Log" : "Edit")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundColor(.onAppAction)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.appAction)
                    .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(16)
        }
        .appCard(padding: 0)
    }

    private var hydrationQuickCard: some View {
        let unit = dailyPreferences.waterUnit

        return VStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: Destination.hydration) {
                HStack(spacing: 12) {
                    ZStack {
                        HydrationProgressRing(
                            progress: waterProgress,
                            lineWidth: 4,
                            tint: ProFeature.hydrationTracking.iconColor
                        )
                        .frame(width: 34, height: 34)

                        Image(systemName: "drop.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(ProFeature.hydrationTracking.iconColor)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hydration")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.appTextPrimary)
                        Text("\(unit.format(todayWaterML)) of \(unit.format(dailyPreferences.dailyWaterGoalML))")
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundColor(.appTextSecondary)
                    }

                    Spacer(minLength: 8)

                    if todayWaterML >= dailyPreferences.dailyWaterGoalML {
                        AppStatusBadge(text: "Goal Met", color: ProFeature.hydrationTracking.iconColor)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.appTextSecondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                ForEach(unit.quickPresets, id: \.label) { preset in
                    Button {
                        addWater(amountML: preset.amountML, label: preset.label)
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundColor(.appTextPrimary)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(Color.appElevatedSurface)
                            .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                                    .strokeBorder(Color.appBorder, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }

                if todayWaterML > 0 {
                    Button {
                        subtractWater(amountML: unit.quickSubtractPreset.amountML)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.appTextSecondary)
                            .frame(width: 40, height: 40)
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
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .appCard(padding: 0)
    }

    // MARK: - Free User Pro Showcase

    private var lockedProShowcase: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Dial in recovery alongside your lifts.")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
                Text("Track supplements with daily reminders, log body weight manually or from Apple Health, and stay on top of hydration — included with ForgeLyte Lift Pro.")
                    .font(.system(size: 13))
                    .foregroundColor(.appTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .appCard()

            LockedProFeatureCard(feature: .supplementTracking) {
                selectedProFeature = .supplementTracking
            }

            LockedProFeatureCard(feature: .weightTracking) {
                selectedProFeature = .weightTracking
            }

            LockedProFeatureCard(feature: .hydrationTracking) {
                selectedProFeature = .hydrationTracking
            }

            Button {
                selectedProFeature = .supplementTracking
            } label: {
                Text(
                    SubscriptionOfferPresentation.settingsUpgradeTitle(
                        isMonthlyTrialEligible: revenueCatService.hasEligibleMonthlyTrial
                    )
                )
            }
            .buttonStyle(AppPrimaryButtonStyle())
            .padding(.top, 4)
        }
    }

    // MARK: - Actions

    private func toggleSupplementToday(_ supplement: Supplement) {
        if let existing = supplement.log(for: todayKey) {
            Haptics.impact(.light)
            modelContext.delete(existing)
        } else {
            Haptics.impact(.medium)
            let log = SupplementLog(date: Date(), takenAt: Date(), supplement: supplement)
            modelContext.insert(log)
            supplement.logs.append(log)
            AnalyticsService.track(.supplementChecked(surface: .dailyHub))
        }
        supplement.updatedAt = .now
        try? modelContext.save()
        WatchConnectivityManager.shared.syncToWatch()
    }

    private func addWater(amountML: Double, label: String) {
        let wasComplete = todayWaterML >= dailyPreferences.dailyWaterGoalML
        let reachedGoalNow = !wasComplete && (todayWaterML + amountML) >= dailyPreferences.dailyWaterGoalML
        let entry = WaterEntry(date: Date(), amountML: amountML, label: label)
        modelContext.insert(entry)
        try? modelContext.save()
        WatchConnectivityManager.shared.syncToWatch()

        AnalyticsService.track(
            .hydrationLogged(source: .quickPour, surface: .dailyHub, goalReached: reachedGoalNow)
        )

        if reachedGoalNow {
            Haptics.success()
            let unit = dailyPreferences.waterUnit
            let newTotal = todayWaterML + amountML
            withAnimation(.easeOut(duration: 0.22)) {
                hydrationCelebration = HydrationGoalCelebration(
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

    private func syncHealthKitWeightIfEnabled() async {
        guard revenueCatService.canAccess(.weightTracking) else { return }
        let importedCount = await HealthKitWeightService.shared.syncFromAppleHealth(
            in: modelContext,
            hasProAccess: true
        )
        if importedCount > 0 {
            AnalyticsService.track(.bodyWeightHealthSynced(importedCount: importedCount))
        }
    }
}

struct HydrationProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 14
    var tint: Color = ProFeature.hydrationTracking.iconColor

    private var clamped: Double {
        min(max(progress, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.appBorder, lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: clamped)
                .stroke(
                    tint,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.45, dampingFraction: 0.82), value: clamped)
        }
    }
}

#Preview {
    DailyView()
        .environmentObject(RevenueCatService.shared)
        .modelContainer(for: [
            Workout.self, Exercise.self, Bodypart.self,
            ExerciseSet.self, WorkoutTemplate.self, WorkoutTemplateExercise.self,
            Supplement.self, SupplementLog.self, BodyWeightEntry.self, WaterEntry.self,
        ])
}
