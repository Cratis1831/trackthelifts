//
//  WatchWorkoutSummaryView.swift
//  TrackTheLiftsWatch
//

import SwiftUI

struct WatchWorkoutSummaryView: View {
    @Environment(WatchStore.self) private var store
    let summary: WatchCompletionSummary
    let onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 7) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(.green)

                Text(summary.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(WatchDesign.textPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                    statTile("TIME", WatchDesign.formatDuration(summary.duration))
                    statTile("SETS", "\(summary.completedSets)")
                    statTile("VOLUME", "\(WatchDesign.formatWeight(summary.totalVolume)) \(summary.unitLabel)")
                    if let avgHR = summary.averageHeartRate {
                        statTile("AVG BPM", "\(Int(avgHR.rounded()))")
                    } else {
                        statTile("KCAL", "\(Int(summary.activeCalories.rounded()))")
                    }
                }

                Button(action: onDone) {
                    Text("Done")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(store.onAccentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(store.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private func statTile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundStyle(WatchDesign.textTertiary)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(WatchDesign.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(WatchDesign.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(WatchDesign.border, lineWidth: 1)
        }
    }
}
