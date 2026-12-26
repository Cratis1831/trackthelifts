//
//  SupplementEditorSheet.swift
//  TrackTheLifts
//

import SwiftUI
import SwiftData

struct SupplementEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    var supplement: Supplement? = nil
    var nextSortOrder: Int = 0

    @State private var name: String = ""
    @State private var dosage: String = ""
    @State private var timeOfDay: SupplementTimeOfDay = .morning
    @State private var iconName: String = "pills.fill"
    @State private var colorHex: String = "#F59E0B"
    @State private var notes: String = ""
    @State private var reminderEnabled: Bool = false
    @State private var reminderTime: Date = Calendar.current.date(from: DateComponents(hour: 8, minute: 0)) ?? Date()
    @State private var didApplyPreset = false
    @State private var showNotificationDeniedAlert = false

    private var isEditing: Bool { supplement != nil }

    var body: some View {
        NavigationStack {
            Form {
                if !isEditing {
                    Section("Quick Fill") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(SupplementPreset.curated) { preset in
                                    Button {
                                        Haptics.selection()
                                        applyPreset(preset)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: preset.iconName)
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundColor(Color.fromHex(preset.colorHex))
                                            Text(preset.name)
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(.appTextPrimary)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.appElevatedSurface)
                                        .clipShape(Capsule())
                                        .overlay {
                                            Capsule().strokeBorder(Color.appBorder, lineWidth: 1)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .listRowBackground(Color.appSurface)
                }

                Section("Supplement Info") {
                    TextField("Name (e.g., Creatine)", text: $name)
                        .textInputAutocapitalization(.words)
                    TextField("Dosage (e.g., 5 g, 5000 IU, 2 caps)", text: $dosage)
                    Picker("Time of Day", selection: $timeOfDay) {
                        ForEach(SupplementTimeOfDay.allCases) { slot in
                            Label(slot.title, systemImage: slot.iconName).tag(slot)
                        }
                    }
                    .tint(.appAccent)
                    TextField("Notes (optional, e.g. take with food)", text: $notes)
                }
                .listRowBackground(Color.appSurface)

                Section("Daily Reminder") {
                    Toggle("Remind me daily", isOn: $reminderEnabled)
                        .tint(.appToggleTint)

                    if reminderEnabled {
                        DatePicker(
                            "Reminder Time",
                            selection: $reminderTime,
                            displayedComponents: .hourAndMinute
                        )
                        .tint(.appAccent)
                    }
                }
                .listRowBackground(Color.appSurface)

                Section("Color") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 12) {
                        ForEach(SupplementPreset.curatedSwatches, id: \.self) { hex in
                            Button {
                                Haptics.selection()
                                colorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color.fromHex(hex))
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white, lineWidth: colorHex == hex ? 2.5 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.appSurface)

                Section("Icon") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(SupplementPreset.supplementIcons, id: \.self) { icon in
                            let selected = iconName == icon
                            Button {
                                Haptics.selection()
                                iconName = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(selected ? .black : Color.fromHex(colorHex))
                                    .frame(width: 40, height: 40)
                                    .background(
                                        RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous)
                                            .fill(selected ? Color.fromHex(colorHex) : Color.fromHex(colorHex).opacity(0.14))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Color.appSurface)

                if let supplement {
                    Section {
                        Button(role: .destructive) {
                            NotificationService.shared.removeSupplementReminder(id: supplement.id)
                            modelContext.delete(supplement)
                            try? modelContext.save()
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Delete Supplement")
                                Spacer()
                            }
                        }
                    }
                    .listRowBackground(Color.appSurface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.appCanvas)
            .navigationTitle(isEditing ? "Edit Supplement" : "Add Supplement")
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
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Notifications Disabled", isPresented: $showNotificationDeniedAlert) {
                Button("OK") { dismiss() }
            } message: {
                Text("Your supplement was saved, but notifications are off for ForgeLyte Lift. Enable them in iOS Settings to receive reminders.")
            }
            .onAppear {
                if let supplement {
                    name = supplement.name
                    dosage = supplement.dosage
                    timeOfDay = supplement.timeOfDay
                    iconName = supplement.iconName
                    colorHex = supplement.colorHex
                    notes = supplement.notes
                    reminderEnabled = supplement.reminderEnabled
                    reminderTime = supplement.reminderDate
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func applyPreset(_ preset: SupplementPreset) {
        didApplyPreset = true
        name = preset.name
        dosage = preset.dosage
        timeOfDay = preset.timeOfDay
        iconName = preset.iconName
        colorHex = preset.colorHex
        notes = preset.notes
        if let date = Calendar.current.date(from: DateComponents(hour: preset.timeOfDay.defaultReminderHour, minute: 0)) {
            reminderTime = date
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let timeComponents = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        let hour = timeComponents.hour ?? 8
        let minute = timeComponents.minute ?? 0

        let target: Supplement
        if let supplement {
            supplement.name = trimmedName
            supplement.dosage = dosage.trimmingCharacters(in: .whitespacesAndNewlines)
            supplement.timeOfDay = timeOfDay
            supplement.iconName = iconName
            supplement.colorHex = colorHex
            supplement.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            supplement.reminderEnabled = reminderEnabled
            supplement.reminderHour = hour
            supplement.reminderMinute = minute
            supplement.updatedAt = .now
            target = supplement
        } else {
            let created = Supplement(
                name: trimmedName,
                dosage: dosage.trimmingCharacters(in: .whitespacesAndNewlines),
                timeOfDay: timeOfDay,
                iconName: iconName,
                colorHex: colorHex,
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                reminderEnabled: reminderEnabled,
                reminderHour: hour,
                reminderMinute: minute,
                sortOrder: nextSortOrder
            )
            modelContext.insert(created)
            target = created
        }

        try? modelContext.save()
        Haptics.success()

        let analyticsSource: SupplementAnalyticsSource = isEditing ? .edit : (didApplyPreset ? .preset : .custom)
        AnalyticsService.track(.supplementSaved(source: analyticsSource, hasReminder: reminderEnabled))

        if reminderEnabled {
            Task {
                let allowed = await NotificationService.shared.syncSupplementReminder(for: target)
                await MainActor.run {
                    if allowed {
                        dismiss()
                    } else {
                        target.reminderEnabled = false
                        try? modelContext.save()
                        showNotificationDeniedAlert = true
                    }
                }
            }
        } else {
            NotificationService.shared.removeSupplementReminder(id: target.id)
            dismiss()
        }
    }
}
