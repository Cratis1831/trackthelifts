//
//  WatchWorkoutSummaryView.swift
//  TrackTheLiftsWatch
//

import SwiftUI
import WatchKit

struct WatchWorkoutSummaryView: View {
    @Environment(WatchStore.self) private var store
    let summary: WatchCompletionSummary
    let onDone: () -> Void

    @State private var ringProgress: CGFloat = 0
    @State private var badgePop = false
    @State private var burstExpanded = false
    @State private var statsRevealed = false

    private let sparkAngles: [Double] = stride(from: 0.0, to: 360.0, by: 45.0).map { $0 }

    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                // Celebratory animated ForgeLyte completion seal
                ZStack {
                    // Expanding shockwave ring
                    Circle()
                        .stroke(Color.green.opacity(burstExpanded ? 0 : 0.55), lineWidth: 2)
                        .frame(width: 28, height: 28)
                        .scaleEffect(burstExpanded ? 1.85 : 0.75)

                    // Subtle geometric radial forge sparks
                    ForEach(sparkAngles, id: \.self) { angle in
                        Capsule()
                            .fill(angle.truncatingRemainder(dividingBy: 90) == 0 ? store.accentColor : Color.green)
                            .frame(width: 2, height: burstExpanded ? 5 : 2)
                            .offset(y: burstExpanded ? -22 : -12)
                            .rotationEffect(.degrees(angle))
                            .opacity(burstExpanded ? 0 : 0.9)
                    }

                    // Drawn circular completion ring
                    Circle()
                        .stroke(WatchDesign.border, lineWidth: 2.5)
                        .frame(width: 32, height: 32)

                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(
                            Color.green,
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                        )
                        .frame(width: 32, height: 32)
                        .rotationEffect(.degrees(-90))

                    // Popping checkmark badge
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.green)
                        .scaleEffect(badgePop ? 1.0 : 0.25)
                        .opacity(badgePop ? 1.0 : 0.0)
                }
                .frame(height: 34)

                VStack(spacing: 1) {
                    Text("WORKOUT COMPLETE")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(.green)

                    Text(summary.title)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(WatchDesign.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(1)
                }
                .opacity(statsRevealed ? 1 : 0)
                .offset(y: statsRevealed ? 0 : 6)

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
                .opacity(statsRevealed ? 1 : 0)
                .offset(y: statsRevealed ? 0 : 10)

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
                .opacity(statsRevealed ? 1 : 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.45)) {
                ringProgress = 1.0
            }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.56).delay(0.08)) {
                badgePop = true
            }
            withAnimation(.easeOut(duration: 0.65).delay(0.12)) {
                burstExpanded = true
            }
            withAnimation(.easeOut(duration: 0.34).delay(0.22)) {
                statsRevealed = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                WKInterfaceDevice.current().play(.notification)
            }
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
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(WatchDesign.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(WatchDesign.border, lineWidth: 1)
        }
    }
}
