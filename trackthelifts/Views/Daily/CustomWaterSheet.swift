//
//  CustomWaterSheet.swift
//  TrackTheLifts
//

import SwiftUI

struct CustomWaterSheet: View {
    @Environment(\.dismiss) private var dismiss

    private var dailyPreferences = DailyTrackerPreferences.shared

    let onSave: (Double, String) -> Void

    @State private var amountDisplay: Double = 350
    @State private var label: String = "Water"

    private let drinkLabels = ["Water", "Bottle", "Sparkling", "Electrolytes", "Tea"]

    private var unit: WaterUnit { dailyPreferences.waterUnit }
    private var waterTint: Color { ProFeature.hydrationTracking.iconColor }

    private var sliderRange: ClosedRange<Double> {
        switch unit {
        case .ml: return 50...1500
        case .oz: return 2...48
        }
    }

    private var sliderStep: Double {
        switch unit {
        case .ml: return 25
        case .oz: return 1
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                VStack(spacing: 6) {
                    Text("\(Int(round(amountDisplay))) \(unit.symbol)")
                        .font(.system(size: 42, weight: .bold))
                        .monospacedDigit()
                        .foregroundColor(waterTint)
                    Text("Adjust amount below")
                        .font(.system(size: 13))
                        .foregroundColor(.appTextSecondary)
                }
                .padding(.top, 12)

                VStack(spacing: 12) {
                    Slider(value: $amountDisplay, in: sliderRange, step: sliderStep)
                        .tint(waterTint)

                    HStack {
                        Text("\(Int(sliderRange.lowerBound)) \(unit.shortSymbol)")
                        Spacer()
                        Text("\(Int(sliderRange.upperBound)) \(unit.shortSymbol)")
                    }
                    .font(.appUtility)
                    .foregroundColor(.appTextTertiary)
                }
                .appCard()

                VStack(alignment: .leading, spacing: 10) {
                    Text("DRINK TYPE")
                        .font(.appUtility)
                        .tracking(1.0)
                        .foregroundColor(.appTextTertiary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(drinkLabels, id: \.self) { item in
                                let selected = label == item
                                Button {
                                    Haptics.selection()
                                    label = item
                                } label: {
                                    Text(item)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(selected ? .black : .appTextPrimary)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 8)
                                        .background(selected ? waterTint : Color.appElevatedSurface)
                                        .clipShape(Capsule())
                                        .overlay {
                                            Capsule().strokeBorder(selected ? waterTint : Color.appBorder, lineWidth: 1)
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .appCard()

                Spacer()
            }
            .padding(.horizontal, 20)
            .background(Color.appCanvas.ignoresSafeArea())
            .navigationTitle("Custom Pour")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.appTextSecondary)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let ml = unit.toML(amountDisplay)
                        onSave(ml, label)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(.appAccent)
                }
            }
            .onAppear {
                amountDisplay = unit == .ml ? 350 : 12
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
    }
}
