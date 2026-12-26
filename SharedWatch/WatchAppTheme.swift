//
//  WatchAppTheme.swift
//  TrackTheLiftsWatch
//

import SwiftUI

/// Matches ForgeLyte Lift's iOS `AppDesign` and `AppTheme` palette so the Watch app and
/// Watch complications share the exact visual language of the phone app.
enum WatchDesign {
    static let canvas = Color.black
    static let surface = Color(red: 17 / 255, green: 20 / 255, blue: 25 / 255)
    static let elevatedSurface = Color(red: 23 / 255, green: 27 / 255, blue: 33 / 255)
    static let border = Color(red: 40 / 255, green: 46 / 255, blue: 54 / 255)
    static let textPrimary = Color(red: 241 / 255, green: 243 / 255, blue: 245 / 255)
    static let textSecondary = Color(red: 150 / 255, green: 157 / 255, blue: 168 / 255)
    static let textTertiary = Color(red: 112 / 255, green: 120 / 255, blue: 132 / 255)

    static let cardRadius: CGFloat = 12
    static let compactRadius: CGFloat = 9

    static func accentColor(for rawTheme: String) -> Color {
        switch rawTheme {
        case "white": return .white
        case "orange": return .orange
        case "red": return .red
        case "pink": return .pink
        case "purple": return .purple
        case "indigo": return .indigo
        case "blue": return .blue
        case "teal": return .teal
        case "green": return .green
        default: return .indigo
        }
    }

    static func contrastingForeground(for rawTheme: String) -> Color {
        rawTheme == "white" ? .black : .white
    }

    static func colorFromHex(_ hex: String, fallback: Color = .indigo) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&int), cleaned.count == 6 else {
            return fallback
        }
        let r = (int >> 16) & 0xFF
        let g = (int >> 8) & 0xFF
        let b = int & 0xFF
        return Color(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: 1
        )
    }

    static func formatWeight(_ value: Double) -> String {
        if value == 0 { return "0" }
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }

    static func formatDuration(_ interval: TimeInterval) -> String {
        let totalSeconds = max(0, Int(interval))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    static func formatRestCountdown(_ interval: TimeInterval) -> String {
        let totalSeconds = max(0, Int(ceil(interval)))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}
