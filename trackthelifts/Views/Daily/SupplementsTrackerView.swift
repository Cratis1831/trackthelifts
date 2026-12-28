//
//  SupplementsTrackerView.swift
//  TrackTheLifts
//

import SwiftUI
import SwiftData

struct SupplementsTrackerView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(
        filter: #Predicate<Supplement> { !$0.isArchived && !$0.isDeleted },
        sort: \Supplement.sortOrder
    )
    private var supplements: [Supplement]

    @State private var showingAddSheet = false
    @State private var editingSupplement: Supplement?

    private var todayKey: String {
        DateKey.string(from: Date())
    }

    private var groupedSupplements: [(SupplementTimeOfDay, [Supplement])] {
        SupplementTimeOfDay.allCases.compactMap { slot in
            let items = supplements.filter { $0.timeOfDay == slot }
            return items.isEmpty ? nil : (slot, items)
        }
    }

    private var takenTodayCount: Int {
        supplements.filter { $0.isTaken(on: todayKey) }.count
    }

    private var averageSevenDayAdherence: Double {
        guard !supplements.isEmpty else { return 0 }
        let rates = supplements.map {
            StreakCalculator.adherenceRate(completedDayKeys: $0.loggedDayKeys, days: 7)
        }
        return rates.reduce(0, +) / Double(rates.count)
    }

    private var remainingPresets: [SupplementPreset] {
        SupplementPreset.remaining(excluding: supplements.map(\.name))
    }

    var body: some View {
        ZStack {
            Color.appCanvas.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    if !supplements.isEmpty {
                        overviewHeaderCard
                    }

                    if supplements.isEmpty {
                        EmptyStateView(
                            systemImage: "pills.fill",
                            title: "Your Supplement Stack",
                            message: "Track daily supplements with dosage, schedule, streaks, and custom reminders.",
                            actionTitle: "Add Supplement",
                            action: { showingAddSheet = true }
                        )
                        .padding(.top, 12)
                    } else {
                        ForEach(groupedSupplements, id: \.0) { slot, items in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 8) {
                                    Image(systemName: slot.iconName)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(ProFeature.supplementTracking.iconColor)
                                    Text(slot.title.uppercased())
                                        .font(.appUtility)
                                        .tracking(1.1)
                                        .foregroundColor(.appTextSecondary)
                                    Spacer()
                                    let done = items.filter { $0.isTaken(on: todayKey) }.count
                                    Text("\(done)/\(items.count)")
                                        .font(.appUtility)
                                        .foregroundColor(.appTextTertiary)
                                }

                                VStack(spacing: 10) {
                                    ForEach(items) { supplement in
                                        supplementRowCard(supplement)
                                    }
                                }
                            }
                        }
                    }

                    if !remainingPresets.isEmpty {
                        curatedSuggestionsCard
                    }
                }
                .padding(20)
                .padding(.bottom, 12)
            }
        }
        .navigationTitle("Supplements")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.impact(.light)
                    showingAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.appAccent)
                }
                .accessibilityLabel("Add Supplement")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            SupplementEditorSheet(nextSortOrder: supplements.count)
        }
        .sheet(item: $editingSupplement) { supplement in
            SupplementEditorSheet(supplement: supplement, nextSortOrder: supplements.count)
        }
    }

    private var overviewHeaderCard: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TODAY'S STACK")
                    .font(.appUtility)
                    .tracking(1.0)
                    .foregroundColor(.appTextTertiary)
                Text("\(takenTodayCount) of \(supplements.count)")
                    .font(.system(size: 26, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(.appTextPrimary)
                Text("supplements taken")
                    .font(.system(size: 12))
                    .foregroundColor(.appTextSecondary)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 6) {
                AppStatusBadge(
                    text: "\(Int(round(averageSevenDayAdherence * 100)))% 7d",
                    color: ProFeature.supplementTracking.iconColor
                )
                let remaining = max(0, supplements.count - takenTodayCount)
                Text(remaining == 0 ? "All done today" : "\(remaining) left today")
                    .font(.system(size: 12))
                    .foregroundColor(.appTextSecondary)
            }
        }
        .appCard()
    }

    private func supplementRowCard(_ supplement: Supplement) -> some View {
        let taken = supplement.isTaken(on: todayKey)
        let streak = StreakCalculator.currentStreak(completedDayKeys: supplement.loggedDayKeys)
        let adherence = Int(round(StreakCalculator.adherenceRate(completedDayKeys: supplement.loggedDayKeys, days: 7) * 100))

        return HStack(spacing: 14) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.74)) {
                    toggleToday(supplement)
                }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                        .fill(taken ? supplement.accentColor : supplement.accentColor.opacity(0.14))
                        .frame(width: 42, height: 42)
                        .overlay {
                            RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                                .strokeBorder(supplement.accentColor.opacity(taken ? 0 : 0.35), lineWidth: 1)
                        }

                    Image(systemName: taken ? "checkmark" : supplement.iconName)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(taken ? .black : supplement.accentColor)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(taken ? "Mark \(supplement.name) not taken" : "Mark \(supplement.name) taken")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(supplement.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.appTextPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)

                    if !supplement.dosage.isEmpty {
                        Text(supplement.dosage)
                            .font(.appUtility)
                            .foregroundColor(.appTextSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.appElevatedSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 10) {
                    if streak > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text("\(streak)d")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundColor(ProFeature.supplementTracking.iconColor)
                        .fixedSize()
                    }

                    Text("\(adherence)% 7d")
                        .font(.system(size: 12))
                        .monospacedDigit()
                        .foregroundColor(.appTextSecondary)
                        .fixedSize()

                    if supplement.reminderEnabled {
                        HStack(spacing: 3) {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 9))
                            Text(supplement.formattedReminderTime)
                                .font(.system(size: 12))
                                .monospacedDigit()
                        }
                        .foregroundColor(.appTextTertiary)
                        .fixedSize()
                    }
                }

                if !supplement.notes.isEmpty {
                    Text(supplement.notes)
                        .font(.system(size: 12))
                        .foregroundColor(.appTextTertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            Button {
                editingSupplement = supplement
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.appTextSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit \(supplement.name)")
        }
        .appCard(padding: 14)
        .contextMenu {
            Button {
                editingSupplement = supplement
            } label: {
                Label("Edit Supplement", systemImage: "pencil")
            }
            Button(role: .destructive) {
                deleteSupplement(supplement)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    private var curatedSuggestionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Popular Stack Presets")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.appTextPrimary)
                Text("Tap any preset to add it immediately")
                    .font(.system(size: 12))
                    .foregroundColor(.appTextSecondary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(remainingPresets) { preset in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            addPreset(preset)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            IconTile(color: Color.fromHex(preset.colorHex), size: 30) {
                                Image(systemName: preset.iconName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.appTextPrimary)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.appTextPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                Text(preset.dosage)
                                    .font(.system(size: 11))
                                    .foregroundColor(.appTextSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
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

    private func toggleToday(_ supplement: Supplement) {
        if let existing = supplement.log(for: todayKey) {
            Haptics.impact(.light)
            modelContext.delete(existing)
        } else {
            Haptics.impact(.medium)
            let log = SupplementLog(date: Date(), takenAt: Date(), supplement: supplement)
            modelContext.insert(log)
            supplement.logs.append(log)
            AnalyticsService.track(.supplementChecked(surface: .trackerDetail))
        }
        supplement.updatedAt = .now
        try? modelContext.save()
        WatchConnectivityManager.shared.syncToWatch()
    }

    private func addPreset(_ preset: SupplementPreset) {
        Haptics.impact(.medium)
        let item = Supplement(
            name: preset.name,
            dosage: preset.dosage,
            timeOfDay: preset.timeOfDay,
            iconName: preset.iconName,
            colorHex: preset.colorHex,
            notes: preset.notes,
            sortOrder: supplements.count
        )
        modelContext.insert(item)
        try? modelContext.save()
        WatchConnectivityManager.shared.syncToWatch()
        AnalyticsService.track(.supplementSaved(source: .preset, hasReminder: false))
    }

    private func deleteSupplement(_ supplement: Supplement) {
        Haptics.impact(.light)
        NotificationService.shared.removeSupplementReminder(id: supplement.id)
        modelContext.delete(supplement)
        try? modelContext.save()
        WatchConnectivityManager.shared.syncToWatch()
    }
}
