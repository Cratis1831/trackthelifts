//
//  LiftStatusWidget.swift
//  TrackTheLiftsWatchWidgets
//

import SwiftUI
import WidgetKit

struct LiftStatusEntry: TimelineEntry {
    let date: Date
    let state: WatchWidgetSharedState
}

struct LiftStatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> LiftStatusEntry {
        LiftStatusEntry(
            date: .now,
            state: WatchWidgetSharedState(
                accentThemeRaw: WatchWidgetSharedState.loadFromSharedDefaults().accentThemeRaw,
                isPro: false,
                isWorkoutActive: false,
                activeWorkoutTitle: nil,
                currentExerciseName: nil,
                completedSets: 0,
                totalSets: 0,
                restTimerEndDate: nil,
                restTimerDuration: nil,
                todayWaterML: nil,
                dailyWaterGoalML: nil,
                waterUnitRaw: "oz",
                supplementsTaken: nil,
                supplementsTotal: nil,
                updatedAt: .now
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (LiftStatusEntry) -> Void) {
        var state = WatchWidgetSharedState.loadFromSharedDefaults()
        if context.isPreview {
            state.isWorkoutActive = false
            state.restTimerEndDate = nil
            state.restTimerDuration = nil
        }
        completion(LiftStatusEntry(date: .now, state: state))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LiftStatusEntry>) -> Void) {
        let now = Date()
        let state = WatchWidgetSharedState.loadFromSharedDefaults()
        var entries: [LiftStatusEntry] = [
            LiftStatusEntry(date: now, state: state),
        ]

        // If a rest timer is running, schedule a clean transition entry right when it expires.
        if let endDate = state.restTimerEndDate, endDate > now {
            var postTimerState = state
            postTimerState.restTimerEndDate = nil
            postTimerState.restTimerDuration = nil
            entries.append(LiftStatusEntry(date: endDate.addingTimeInterval(1), state: postTimerState))
            completion(Timeline(entries: entries, policy: .atEnd))
        } else {
            let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
            completion(Timeline(entries: entries, policy: .after(nextRefresh)))
        }
    }
}

struct LiftStatusWidget: Widget {
    let kind: String = "ForgeLyteWatchStatus"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LiftStatusProvider()) { entry in
            LiftStatusWidgetView(entry: entry)
                .containerBackground(WatchDesign.canvas, for: .widget)
        }
        .configurationDisplayName("ForgeLyte Lift")
        .description("Quick-launch workouts, track active sets, and glance at your rest timer.")
        .supportedFamilies([
            .accessoryCircular,
            .accessoryCorner,
            .accessoryRectangular,
            .accessoryInline,
        ])
    }
}

/// Pure vector SwiftUI `Shape` of the ForgeLyte Lift anvil + barbell mark.
/// Using a native vector `Shape` with `.unredacted()` ensures crisp rendering at every
/// watchOS complication size and prevents WidgetKit from redacting a bitmap `Image` into a
/// solid faded square on accented/tinted watch faces or in the complication gallery.
struct ForgeLyteLogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height)
        let ox = rect.minX + (rect.width - s) / 2
        let oy = rect.minY + (rect.height - s) / 2

        func pt(_ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
            CGPoint(x: ox + nx * s, y: oy + ny * s)
        }

        func addPoly(_ points: [(CGFloat, CGFloat)], to path: inout Path) {
            guard let first = points.first else { return }
            path.move(to: pt(first.0, first.1))
            for p in points.dropFirst() {
                path.addLine(to: pt(p.0, p.1))
            }
            path.closeSubpath()
        }

        var path = Path()

        // Left & right barbell weight plates
        let plates: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0.0508, 0.3047, 0.0313, 0.0781), // outer left
            (0.0977, 0.2461, 0.0508, 0.1953), // mid left
            (0.1641, 0.2188, 0.0508, 0.2461), // inner left
            (0.7813, 0.2188, 0.0508, 0.2461), // inner right
            (0.8477, 0.2461, 0.0508, 0.1953), // mid right
            (0.9141, 0.3047, 0.0313, 0.0781), // outer right
        ]
        for (x, y, w, h) in plates {
            path.addRect(CGRect(x: ox + x * s, y: oy + y * s, width: w * s, height: h * s))
        }

        // Left & right L-arms
        addPoly([
            (0.2305, 0.3242), (0.4492, 0.3242), (0.4492, 0.4922),
            (0.3984, 0.4922), (0.3984, 0.3711), (0.2305, 0.3711),
        ], to: &path)

        addPoly([
            (0.5547, 0.3242), (0.7617, 0.3242), (0.7617, 0.3711),
            (0.6094, 0.3711), (0.6094, 0.4453), (0.5547, 0.4922),
        ], to: &path)

        // Center upward arrow + forged anvil base
        addPoly([
            (0.5000, 0.1836),
            (0.6211, 0.2969),
            (0.5430, 0.2969),
            (0.5352, 0.3047),
            (0.5352, 0.5156),
            (0.8086, 0.5195),
            (0.7617, 0.5664),
            (0.7109, 0.5664),
            (0.6562, 0.5859),
            (0.6250, 0.6172),
            (0.6133, 0.6445),
            (0.6133, 0.6797),
            (0.6250, 0.7070),
            (0.6562, 0.7344),
            (0.6953, 0.7461),
            (0.7305, 0.8125),
            (0.5547, 0.8125),
            (0.5000, 0.7344),
            (0.4453, 0.8125),
            (0.2695, 0.8125),
            (0.3008, 0.7500),
            (0.3359, 0.7383),
            (0.3750, 0.7031),
            (0.3867, 0.6758),
            (0.3867, 0.6484),
            (0.3711, 0.6133),
            (0.3359, 0.5820),
            (0.2891, 0.5664),
            (0.2344, 0.5664),
            (0.1875, 0.5195),
            (0.4453, 0.5195),
            (0.4492, 0.7070),
            (0.5586, 0.6250),
            (0.5508, 0.6211),
            (0.4688, 0.6641),
            (0.4688, 0.3008),
            (0.3828, 0.2969),
        ], to: &path)

        return path
    }
}

struct LiftStatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LiftStatusEntry

    private var state: WatchWidgetSharedState { entry.state }
    private var accent: Color { WatchDesign.accentColor(for: state.accentThemeRaw) }

    private var deepLinkURL: URL {
        if isRestActive {
            return URL(string: "\(WatchSyncConstants.deepLinkScheme)://rest")!
        }
        return URL(string: "\(WatchSyncConstants.deepLinkScheme)://workout")!
    }

    private var isRestActive: Bool {
        guard let end = state.restTimerEndDate else { return false }
        return end > entry.date
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                circularView
            case .accessoryCorner:
                cornerView
            case .accessoryRectangular:
                rectangularView
            case .accessoryInline:
                inlineView
            default:
                circularView
            }
        }
        .widgetURL(deepLinkURL)
    }

    private func appLogo(size: CGFloat) -> some View {
        ForgeLyteLogoShape()
            .frame(width: size, height: size)
            .widgetAccentable()
            .unredacted()
    }

    // MARK: - Circular Complication

    @ViewBuilder
    private var circularView: some View {
        if isRestActive,
           let endDate = state.restTimerEndDate,
           let startDate = state.restTimerStartDate {
            ZStack {
                ProgressView(timerInterval: startDate...endDate, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    Text(timerInterval: startDate...endDate, countsDown: true)
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(accent)
                }
                .progressViewStyle(.circular)
                .tint(accent)
            }
        } else if state.isWorkoutActive {
            ZStack {
                AccessoryWidgetBackground()
                Circle()
                    .stroke(accent.opacity(0.25), lineWidth: 3.5)
                    .padding(2)
                Circle()
                    .trim(from: 0, to: max(state.workoutProgress, 0.05))
                    .stroke(accent, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(2)
                    .widgetAccentable()
                appLogo(size: 24)
                    .foregroundStyle(WatchDesign.textPrimary)
            }
        } else {
            ZStack {
                AccessoryWidgetBackground()
                appLogo(size: 32)
                    .foregroundStyle(accent)
            }
        }
    }

    // MARK: - Corner Complication

    @ViewBuilder
    private var cornerView: some View {
        if isRestActive, let endDate = state.restTimerEndDate, let startDate = state.restTimerStartDate {
            Image(systemName: "timer")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(accent)
                .widgetLabel {
                    Text(timerInterval: startDate...endDate, countsDown: true)
                        .monospacedDigit()
                }
        } else if state.isWorkoutActive {
            appLogo(size: 24)
                .foregroundStyle(accent)
                .widgetLabel {
                    Text("\(state.completedSets)/\(state.totalSets) sets")
                        .monospacedDigit()
                }
        } else {
            appLogo(size: 24)
                .foregroundStyle(accent)
                .widgetLabel {
                    Text("Lift")
                }
        }
    }

    // MARK: - Rectangular (Smart Stack & Modular)

    @ViewBuilder
    private var rectangularView: some View {
        if isRestActive,
           let endDate = state.restTimerEndDate,
           let startDate = state.restTimerStartDate {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(accent)
                    Text("REST TIMER")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                    Spacer()
                    Text(timerInterval: startDate...endDate, countsDown: true)
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(WatchDesign.textPrimary)
                }

                if let exercise = state.currentExerciseName {
                    Text(exercise)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WatchDesign.textSecondary)
                        .lineLimit(1)
                }

                ProgressView(timerInterval: startDate...endDate, countsDown: true) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .tint(accent)
            }
        } else if state.isWorkoutActive {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    appLogo(size: 14)
                        .foregroundStyle(accent)
                    Text(state.activeWorkoutTitle ?? "Active Workout")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WatchDesign.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(state.completedSets)/\(state.totalSets)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                }

                if let exercise = state.currentExerciseName {
                    Text(exercise)
                        .font(.system(size: 11))
                        .foregroundStyle(WatchDesign.textSecondary)
                        .lineLimit(1)
                }

                ProgressView(value: state.workoutProgress)
                    .tint(accent)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    appLogo(size: 15)
                        .foregroundStyle(accent)
                    Text("ForgeLyte Lift")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WatchDesign.textPrimary)
                }

                Text("Tap to start a workout")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchDesign.textSecondary)

                if state.isPro, let waterML = state.todayWaterML, let goalML = state.dailyWaterGoalML, goalML > 0 {
                    let pct = Int(round(min(waterML / goalML, 1.0) * 100))
                    HStack(spacing: 4) {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.cyan)
                        Text("Hydration \(pct)%")
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(WatchDesign.textSecondary)
                    }
                }
            }
        }
    }

    // MARK: - Inline Complication

    @ViewBuilder
    private var inlineView: some View {
        if isRestActive, let endDate = state.restTimerEndDate, let startDate = state.restTimerStartDate {
            HStack(spacing: 4) {
                Image(systemName: "timer")
                Text("Rest ")
                + Text(timerInterval: startDate...endDate, countsDown: true)
            }
        } else if state.isWorkoutActive {
            Label {
                Text("\(state.activeWorkoutTitle ?? "Lift") · \(state.completedSets)/\(state.totalSets)")
            } icon: {
                Image("ForgeLyteLogo")
                    .renderingMode(.template)
            }
            .unredacted()
        } else {
            Label {
                Text("ForgeLyte Lift")
            } icon: {
                Image("ForgeLyteLogo")
                    .renderingMode(.template)
            }
            .unredacted()
        }
    }
}
