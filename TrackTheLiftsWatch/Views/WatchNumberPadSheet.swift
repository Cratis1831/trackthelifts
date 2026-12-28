//
//  WatchNumberPadSheet.swift
//  TrackTheLiftsWatch
//

import SwiftUI
import WatchKit

/// Fast watchOS numeric keypad for typing weight (with decimal) or reps directly —
/// eliminates tapping `+` dozens of times when starting from 0.
struct WatchNumberPadSheet: View {
    let title: String
    let unitLabel: String
    let initialValue: Double
    let allowDecimal: Bool
    let maxValue: Double
    let accentColor: Color
    let onAccentColor: Color
    let onCommit: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var input: String
    @State private var isPristine: Bool = true

    init(
        title: String,
        unitLabel: String,
        initialValue: Double,
        allowDecimal: Bool,
        maxValue: Double,
        accentColor: Color,
        onAccentColor: Color,
        onCommit: @escaping (Double) -> Void
    ) {
        self.title = title
        self.unitLabel = unitLabel
        self.initialValue = initialValue
        self.allowDecimal = allowDecimal
        self.maxValue = maxValue
        self.accentColor = accentColor
        self.onAccentColor = onAccentColor
        self.onCommit = onCommit

        if initialValue > 0 {
            let formatted = allowDecimal
                ? WatchDesign.formatWeight(initialValue)
                : String(Int(initialValue.rounded()))
            _input = State(initialValue: formatted)
        } else {
            _input = State(initialValue: "0")
        }
    }

    private var numericValue: Double {
        min(max(Double(input) ?? 0, 0), maxValue)
    }

    var body: some View {
        VStack(spacing: 4) {
            // Top value readout + confirm button
            HStack(spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(input.isEmpty ? "0" : input)
                        .font(.system(size: 21, weight: .bold, design: .monospaced))
                        .foregroundStyle(isPristine ? WatchDesign.textSecondary : WatchDesign.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)

                    if !unitLabel.isEmpty {
                        Text(unitLabel)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(WatchDesign.textTertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 4)

                Button {
                    WKInterfaceDevice.current().play(.success)
                    onCommit(numericValue)
                    dismiss()
                } label: {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(onAccentColor)
                        .frame(width: 42, height: 28)
                        .background(accentColor)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save \(title)")
            }
            .padding(.bottom, 2)

            // 3x4 calculator keypad
            VStack(spacing: 4) {
                keyRow(["1", "2", "3"])
                keyRow(["4", "5", "6"])
                keyRow(["7", "8", "9"])
                bottomRow
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func keyRow(_ digits: [String]) -> some View {
        HStack(spacing: 4) {
            ForEach(digits, id: \.self) { digit in
                keypadButton(label: digit) {
                    appendDigit(digit)
                }
            }
        }
    }

    private var bottomRow: some View {
        HStack(spacing: 4) {
            if allowDecimal {
                keypadButton(label: ".", isSecondary: true) {
                    appendDecimal()
                }
            } else {
                keypadButton(label: "C", isSecondary: true) {
                    clearInput()
                }
            }

            keypadButton(label: "0") {
                appendDigit("0")
            }

            Button {
                backspace()
            } label: {
                Image(systemName: "delete.left.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WatchDesign.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(minHeight: 30)
                    .background(WatchDesign.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.4).onEnded { _ in
                    clearInput()
                }
            )
            .accessibilityLabel("Backspace")
        }
    }

    private func keypadButton(
        label: String,
        isSecondary: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .foregroundStyle(isSecondary ? WatchDesign.textSecondary : WatchDesign.textPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(minHeight: 30)
                .background(isSecondary ? WatchDesign.surface : WatchDesign.elevatedSurface)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func appendDigit(_ digit: String) {
        WKInterfaceDevice.current().play(.click)

        var next: String
        if isPristine || input == "0" {
            next = digit
            isPristine = false
        } else {
            next = input + digit
        }

        // Limit to 1 decimal place for weights and prevent absurdly long numbers
        if let dotIndex = next.firstIndex(of: ".") {
            let fractionCount = next.distance(from: next.index(after: dotIndex), to: next.endIndex)
            if fractionCount > 1 { return }
        }
        if let val = Double(next), val > maxValue {
            return
        }
        if next.count > 6 { return }

        input = next
    }

    private func appendDecimal() {
        WKInterfaceDevice.current().play(.click)
        if isPristine {
            input = "0."
            isPristine = false
            return
        }
        guard !input.contains(".") else { return }
        input = (input.isEmpty ? "0" : input) + "."
    }

    private func backspace() {
        WKInterfaceDevice.current().play(.click)
        if isPristine {
            input = "0"
            isPristine = false
            return
        }
        guard !input.isEmpty else {
            input = "0"
            return
        }
        input.removeLast()
        if input.isEmpty {
            input = "0"
        }
    }

    private func clearInput() {
        WKInterfaceDevice.current().play(.click)
        input = "0"
        isPristine = false
    }
}
