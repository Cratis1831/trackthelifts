//
//  WatchDailyView.swift
//  TrackTheLiftsWatch
//

import SwiftUI

/// Secondary swipe page for Pro Daily quick-actions (1-tap Hydration pour & Supplement check-off).
/// Kept off the main Lift screen so workouts remain completely uncluttered.
struct WatchDailyView: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        ScrollView {
            if store.entitlements.hasAnyDailyAccess {
                proContent
            } else {
                freeGateCard
            }
        }
        .navigationTitle("Daily")
    }

    private var proContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.entitlements.canUseHydrationTracking {
                hydrationCard
            }

            if store.entitlements.canUseSupplementTracking {
                supplementsSection
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 12)
    }

    private var hydrationCard: some View {
        let snapshot = store.daily ?? WatchDailySnapshot(
            dayKey: "",
            todayWaterML: 0,
            dailyWaterGoalML: store.preferences.dailyWaterGoalML,
            waterUnitRaw: store.preferences.waterUnitRaw,
            supplements: []
        )
        let waterColor = Color.cyan

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(WatchDesign.border, lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: snapshot.waterProgress)
                        .stroke(waterColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: "drop.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(waterColor)
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text(snapshot.formattedWater(snapshot.todayWaterML))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(WatchDesign.textPrimary)
                    Text("of \(snapshot.formattedWater(snapshot.dailyWaterGoalML))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(WatchDesign.textSecondary)
                }

                Spacer(minLength: 4)

                if snapshot.todayWaterML > 0 {
                    Button {
                        store.removeWater(amountML: snapshot.quickSubtractAmountML)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(WatchDesign.textSecondary)
                            .frame(width: 26, height: 26)
                            .background(WatchDesign.elevatedSurface)
                            .clipShape(Circle())
                            .overlay {
                                Circle()
                                    .strokeBorder(WatchDesign.border, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Subtract water")
                }
            }

            // First two quick-pour presets for fast 1-tap logging
            HStack(spacing: 6) {
                ForEach(snapshot.quickPourPresets.prefix(2), id: \.label) { preset in
                    Button {
                        store.logWater(amountML: preset.amountML)
                    } label: {
                        Text(preset.label)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(WatchDesign.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(WatchDesign.elevatedSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(waterColor.opacity(0.45), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(WatchDesign.surface)
        .clipShape(RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous)
                .strokeBorder(WatchDesign.border, lineWidth: 1)
        }
    }

    @ViewBuilder
    private var supplementsSection: some View {
        let items = store.daily?.supplements ?? []

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("SUPPLEMENTS")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(WatchDesign.textTertiary)
                Spacer()
                if !items.isEmpty {
                    Text("\(items.filter(\.isTakenToday).count)/\(items.count)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(store.accentColor)
                }
            }
            .padding(.horizontal, 4)

            if items.isEmpty {
                Text("Add supplements on iPhone to check them off here.")
                    .font(.system(size: 11))
                    .foregroundStyle(WatchDesign.textTertiary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WatchDesign.surface)
                    .clipShape(RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous))
            } else {
                ForEach(items) { item in
                    let tint = WatchDesign.colorFromHex(item.colorHex, fallback: store.accentColor)
                    Button {
                        store.toggleSupplement(id: item.id)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.isTakenToday ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(item.isTakenToday ? tint : WatchDesign.textTertiary)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.name)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(item.isTakenToday ? WatchDesign.textSecondary : WatchDesign.textPrimary)
                                    .strikethrough(item.isTakenToday, color: WatchDesign.textSecondary)
                                    .lineLimit(1)

                                if !item.dosage.isEmpty {
                                    Text(item.dosage)
                                        .font(.system(size: 10))
                                        .foregroundStyle(WatchDesign.textTertiary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(WatchDesign.surface)
                        .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous)
                                .strokeBorder(
                                    item.isTakenToday ? tint.opacity(0.45) : WatchDesign.border,
                                    lineWidth: 1
                                )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var freeGateCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(store.accentColor)
                Text("FORGELYTE PRO")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(store.accentColor)
            }

            Text("Daily Quick-Log")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(WatchDesign.textPrimary)

            Text("Log hydration and check off supplements from your wrist with Pro on iPhone.")
                .font(.system(size: 11))
                .foregroundStyle(WatchDesign.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WatchDesign.surface)
        .clipShape(RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: WatchDesign.cardRadius, style: .continuous)
                .strokeBorder(WatchDesign.border, lineWidth: 1)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }
}
