//
//  WatchRestTimerOverlay.swift
//  TrackTheLiftsWatch
//

import SwiftUI

/// Clean, dismissible rest countdown overlay with progress ring and instant -15s / +15s / Skip controls.
struct WatchRestTimerOverlay: View {
    @Environment(WatchStore.self) private var store
    let timer: WatchRestTimerState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let rawRemaining = max(0, timer.endDate.timeIntervalSince(context.date))
            let remaining = timer.totalDuration > 0 ? min(rawRemaining, timer.totalDuration) : rawRemaining
            let progress = timer.totalDuration > 0
                ? min(max(remaining / timer.totalDuration, 0), 1)
                : 0
            // Subtract a small epsilon before ceiling so a fresh 90.000s timer never briefly
            // flashes "1:31" on its first frame.
            let displaySeconds = max(0, Int(ceil(max(0, remaining - 0.05))))

            VStack(spacing: 8) {
                HStack {
                    Text("REST")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(store.accentColor)

                    Spacer()

                    Button {
                        store.isRestTimerOverlayPresented = false
                    } label: {
                        Text("Hide")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(WatchDesign.textSecondary)
                    }
                    .buttonStyle(.plain)
                }

                ZStack {
                    Circle()
                        .stroke(WatchDesign.border, lineWidth: 7)

                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            store.accentColor,
                            style: StrokeStyle(lineWidth: 7, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))

                    VStack(spacing: 2) {
                        Text(WatchDesign.formatRestCountdown(TimeInterval(displaySeconds)))
                            .font(.system(size: 26, weight: .bold, design: .monospaced))
                            .foregroundStyle(WatchDesign.textPrimary)
                            .contentTransition(.identity)

                        Text(timer.exerciseName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WatchDesign.textSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                    }
                }
                .frame(width: 104, height: 104)

                HStack(spacing: 6) {
                    adjustButton("-15s") {
                        store.adjustRestTimer(deltaSeconds: -15)
                    }

                    adjustButton("+15s") {
                        store.adjustRestTimer(deltaSeconds: 15)
                    }

                    Button {
                        store.cancelRestTimer()
                    } label: {
                        Text("Skip")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(store.onAccentColor)
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .background(store.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(WatchDesign.canvas.ignoresSafeArea())
        }
    }

    private func adjustButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(WatchDesign.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(WatchDesign.elevatedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(WatchDesign.border, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
    }
}
