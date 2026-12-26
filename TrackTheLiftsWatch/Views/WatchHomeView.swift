//
//  WatchHomeView.swift
//  TrackTheLiftsWatch
//

import SwiftUI

/// Uncluttered gym launcher: 1 tap for a Quick Workout, or 1 tap on any synced routine.
struct WatchHomeView: View {
    @Environment(WatchStore.self) private var store

    private var userRoutines: [WatchRoutineSummary] {
        store.routines.filter { !$0.isStarter }
    }

    private var starterRoutines: [WatchRoutineSummary] {
        store.routines.filter(\.isStarter)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Primary 1-tap start CTA
                Button {
                    store.startEmptyWorkout()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text("Quick Workout")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(store.onAccentColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .background(store.accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)

                if !userRoutines.isEmpty {
                    sectionHeader("Routines")
                    ForEach(userRoutines) { routine in
                        routineRow(routine)
                    }
                }

                if !starterRoutines.isEmpty {
                    sectionHeader("Starter")
                    ForEach(starterRoutines) { routine in
                        routineRow(routine)
                    }
                }

                if store.routines.isEmpty {
                    emptyRoutinesHint
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .navigationTitle("ForgeLyte")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(WatchDesign.textTertiary)
            .padding(.top, 6)
            .padding(.horizontal, 4)
    }

    private func routineRow(_ routine: WatchRoutineSummary) -> some View {
        Button {
            store.startRoutine(routine)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(routine.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(WatchDesign.textPrimary)
                        .lineLimit(1)

                    Text("\(routine.exerciseCount) \(routine.exerciseCount == 1 ? "lift" : "lifts") · \(routine.totalTargetSets) sets")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(WatchDesign.textSecondary)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(store.accentColor)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .background(WatchDesign.surface)
            .clipShape(RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous)
                    .strokeBorder(WatchDesign.border, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    private var emptyRoutinesHint: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Routines sync from iPhone")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WatchDesign.textSecondary)
            Text("Open ForgeLyte Lift on iPhone to sync your routines, or tap Quick Workout above.")
                .font(.system(size: 11))
                .foregroundStyle(WatchDesign.textTertiary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WatchDesign.surface)
        .clipShape(RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous)
                .strokeBorder(WatchDesign.border, lineWidth: 1)
        }
        .padding(.top, 4)
    }
}
