//
//  WatchSetManagerSheet.swift
//  TrackTheLiftsWatch
//

import SwiftUI

/// Lets the user jump back to any previous/completed set, re-edit or uncheck it,
/// classify the current set (Working / Warm-up / Failure), add a set, or swipe to delete a set.
struct WatchSetManagerSheet: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let group = store.currentExerciseGroup {
                    Section {
                        ForEach(group.sets) { set in
                            let isCurrent = set.id == store.selectedSet?.id
                            Button {
                                store.selectSet(id: set.id)
                                dismiss()
                            } label: {
                                HStack(spacing: 8) {
                                    ZStack {
                                        Circle()
                                            .fill(set.isCompleted ? Color.green : (isCurrent ? store.accentColor : WatchDesign.elevatedSurface))
                                            .frame(width: 22, height: 22)

                                        if set.isCompleted {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.black)
                                        } else {
                                            Text("\(set.order + 1)")
                                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                                .foregroundStyle(isCurrent ? store.onAccentColor : WatchDesign.textPrimary)
                                        }
                                    }

                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack(spacing: 4) {
                                            Text("\(WatchDesign.formatWeight(set.weight)) \(store.preferences.weightUnitLabel) × \(set.reps)")
                                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(WatchDesign.textPrimary)
                                                .lineLimit(1)

                                            if let badge = set.setBadgeText {
                                                Text(badge)
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundStyle(set.setTypeRaw == "warmup" ? Color.blue : Color.red)
                                            }
                                        }

                                        Text(set.isCompleted ? "Completed · Tap to edit" : (isCurrent ? "Current set" : "Tap to select"))
                                            .font(.system(size: 10))
                                            .foregroundStyle(isCurrent ? store.accentColor : WatchDesign.textTertiary)
                                    }

                                    Spacer(minLength: 2)
                                }
                            }
                            .listRowBackground(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isCurrent ? WatchDesign.elevatedSurface : WatchDesign.surface)
                                    .overlay {
                                        if isCurrent {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(store.accentColor.opacity(0.7), lineWidth: 1)
                                        }
                                    }
                            )
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    store.deleteSet(id: set.id)
                                    if store.currentExerciseGroup == nil {
                                        dismiss()
                                    }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }

                    if let currentSet = store.selectedSet {
                        Section("Set \(currentSet.order + 1) Type") {
                            HStack(spacing: 4) {
                                setTypeChip("Work", raw: "working", current: currentSet)
                                setTypeChip("Warm", raw: "warmup", current: currentSet)
                                setTypeChip("Fail", raw: "failure", current: currentSet)
                            }
                            .listRowInsets(EdgeInsets(top: 4, leading: 2, bottom: 4, trailing: 2))
                            .listRowBackground(Color.clear)
                        }
                    }

                    Section {
                        Button {
                            store.addSetToCurrentExercise()
                            dismiss()
                        } label: {
                            Label("Add Set", systemImage: "plus.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(store.onAccentColor)
                                .frame(maxWidth: .infinity)
                        }
                        .listRowBackground(store.accentColor)
                    }
                }
            }
            .navigationTitle(store.currentExerciseGroup?.exerciseName ?? "Sets")
        }
    }

    private func setTypeChip(_ title: String, raw: String, current: WatchSetSnapshot) -> some View {
        let isSelected = current.setTypeRaw == raw
        return Button {
            store.setSetType(for: current.id, rawType: raw)
        } label: {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? store.onAccentColor : WatchDesign.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(isSelected ? store.accentColor : WatchDesign.surface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
