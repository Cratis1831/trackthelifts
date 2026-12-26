//
//  WeightEntrySheet.swift
//  TrackTheLifts
//

import SwiftUI
import SwiftData

struct WeightEntrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Query(
        filter: #Predicate<BodyWeightEntry> { !$0.isDeleted },
        sort: \BodyWeightEntry.date,
        order: .reverse
    )
    private var allEntries: [BodyWeightEntry]

    private var weightUnitPreference = WeightUnitPreference.shared

    let initialDate: Date
    var existingEntry: BodyWeightEntry? = nil
    var analyticsSurface: DailyTrackerEntrySurface = .trackerDetail

    @State private var date: Date = Date()
    @State private var weightText: String = ""
    @State private var note: String = ""

    private var unit: WeightUnit { weightUnitPreference.unit }

    private var parsedDisplayWeight: Double? {
        Double(weightText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private var isValidWeight: Bool {
        guard let value = parsedDisplayWeight else { return false }
        return value > 20 && value < 700
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            TextField("0.0", text: $weightText)
                                .keyboardType(.decimalPad)
                                .font(.system(size: 42, weight: .bold))
                                .monospacedDigit()
                                .multilineTextAlignment(.center)
                                .foregroundColor(.appTextPrimary)

                            Text(unit.label)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(.appTextSecondary)
                        }

                        HStack(spacing: 10) {
                            nudgeButton(delta: -0.5)
                            nudgeButton(delta: -0.1)
                            nudgeButton(delta: 0.1)
                            nudgeButton(delta: 0.5)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .listRowBackground(Color.appSurface)

                Section("Details") {
                    DatePicker(
                        "Date",
                        selection: $date,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    .tint(.appAccent)

                    TextField("Note (optional, e.g., morning fasted)", text: $note)
                }
                .listRowBackground(Color.appSurface)

                if let existingEntry {
                    Section {
                        Button(role: .destructive) {
                            let sampleUUID = existingEntry.source == .manual ? existingEntry.healthKitSampleUUID : nil
                            modelContext.delete(existingEntry)
                            try? modelContext.save()
                            if let sampleUUID {
                                Task {
                                    await HealthKitWeightService.shared.deleteSampleIfOwned(uuid: sampleUUID)
                                }
                            }
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Delete Weigh-In")
                                Spacer()
                            }
                        }
                    }
                    .listRowBackground(Color.appSurface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.appCanvas)
            .navigationTitle(existingEntry == nil ? "Log Weight" : "Edit Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.appTextSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(.appAccent)
                    .disabled(!isValidWeight)
                }
            }
            .onAppear {
                date = initialDate
                if let existingEntry {
                    weightText = unit.formatBodyWeight(existingEntry.weightKg, includeUnit: false)
                    note = existingEntry.note
                } else if let latest = allEntries.first {
                    weightText = unit.formatBodyWeight(latest.weightKg, includeUnit: false)
                } else {
                    weightText = unit == .kilograms ? "75.0" : "165.0"
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func nudgeButton(delta: Double) -> some View {
        Button {
            Haptics.selection()
            let current = parsedDisplayWeight ?? (unit == .kilograms ? 75.0 : 165.0)
            let updated = max(20, current + delta)
            weightText = String(format: "%.1f", updated)
        } label: {
            Text(delta > 0 ? "+\(String(format: "%.1f", delta))" : String(format: "%.1f", delta))
                .font(.appUtility)
                .foregroundColor(.appTextPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.appElevatedSurface)
                .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                        .strokeBorder(Color.appBorder, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }

    private func save() {
        guard let displayVal = parsedDisplayWeight, isValidWeight else { return }
        let weightKg = unit.bodyWeightToKilograms(displayVal)
        let targetKey = DateKey.string(from: date)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)

        let savedEntry: BodyWeightEntry
        if let existingEntry {
            existingEntry.date = DateKey.startOfDay(for: date)
            existingEntry.dayKey = targetKey
            existingEntry.weightKg = weightKg
            existingEntry.note = trimmedNote
            existingEntry.source = .manual
            existingEntry.updatedAt = .now
            savedEntry = existingEntry
        } else if let sameDayEntry = allEntries.first(where: { $0.dayKey == targetKey }) {
            sameDayEntry.weightKg = weightKg
            sameDayEntry.note = trimmedNote
            sameDayEntry.source = .manual
            sameDayEntry.updatedAt = .now
            savedEntry = sameDayEntry
        } else {
            let created = BodyWeightEntry(
                date: date,
                weightKg: weightKg,
                note: trimmedNote,
                source: .manual
            )
            modelContext.insert(created)
            savedEntry = created
        }

        try? modelContext.save()
        Haptics.success()
        AnalyticsService.track(
            .bodyWeightLogged(
                source: .manual,
                surface: analyticsSurface,
                isEdit: existingEntry != nil
            )
        )

        Task {
            await HealthKitWeightService.shared.saveManualEntryToAppleHealth(savedEntry)
            try? modelContext.save()
        }

        dismiss()
    }
}
