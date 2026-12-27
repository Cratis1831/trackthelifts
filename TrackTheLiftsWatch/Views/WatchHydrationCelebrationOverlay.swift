//
//  WatchHydrationCelebrationOverlay.swift
//  TrackTheLiftsWatch
//

import SwiftUI
import WatchKit

struct WatchHydrationCelebration: Equatable, Identifiable {
    let id = UUID()
    let totalFormatted: String
    let goalFormatted: String
}

/// Pure SwiftUI sine-wave `Shape` that fills from the bottom of the screen up to `fillLevel`
/// (0 = empty at bottom, 1 = full screen) while undulating smoothly with `phase`.
struct WatchWaterWaveShape: Shape {
    var phase: CGFloat
    var amplitude: CGFloat
    var fillLevel: CGFloat
    var frequency: CGFloat = 1.6

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(phase, fillLevel) }
        set {
            phase = newValue.first
            fillLevel = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let clampedFill = min(max(fillLevel, 0), 1.15)
        let waterTopY = rect.height * (1 - clampedFill)

        path.move(to: CGPoint(x: 0, y: rect.height))
        path.addLine(to: CGPoint(x: 0, y: waterTopY))

        let step: CGFloat = 4
        var x: CGFloat = 0
        while x <= rect.width + step {
            let relativeX = x / max(rect.width, 1)
            let sine = sin(relativeX * .pi * 2 * frequency + phase)
            let y = waterTopY + sine * amplitude
            path.addLine(to: CGPoint(x: min(x, rect.width), y: y))
            x += step
        }

        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        path.closeSubpath()
        return path
    }
}

/// Edge-to-edge celebratory animation shown on Apple Watch when the user crosses their
/// daily hydration target: dual-layer rising cyan waves, subtle rising bubbles, and a crisp
/// ForgeLyte congrats badge.
struct WatchHydrationCelebrationOverlay: View {
    let celebration: WatchHydrationCelebration
    let onDismiss: () -> Void

    @State private var fillLevel: CGFloat = 0.0
    @State private var badgeRevealed = false
    @State private var textRevealed = false
    @State private var startDate = Date()

    private let bubbleSpecs: [(x: CGFloat, size: CGFloat, speed: Double, delay: Double)] = [
        (0.18, 5, 2.3, 0.0),
        (0.34, 3.5, 1.9, 0.3),
        (0.52, 6, 2.6, 0.15),
        (0.68, 4, 2.1, 0.45),
        (0.82, 5, 2.4, 0.2),
        (0.42, 3, 1.8, 0.65),
    ]

    var body: some View {
        ZStack {
            WatchDesign.canvas.ignoresSafeArea()

            // Continuous 60fps animated wave & rising micro-bubbles
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let elapsed = context.date.timeIntervalSince(startDate)
                let frontPhase = CGFloat(elapsed * 3.1)
                let backPhase = CGFloat(-elapsed * 2.2 + 1.4)

                GeometryReader { proxy in
                    ZStack {
                        // Back deeper wave
                        WatchWaterWaveShape(
                            phase: backPhase,
                            amplitude: 8,
                            fillLevel: fillLevel * 1.05,
                            frequency: 1.35
                        )
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.cyan.opacity(0.32),
                                    Color(red: 0.02, green: 0.30, blue: 0.48).opacity(0.45),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Front luminous ForgeLyte cyan wave
                        WatchWaterWaveShape(
                            phase: frontPhase,
                            amplitude: 6,
                            fillLevel: fillLevel,
                            frequency: 1.65
                        )
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color.cyan.opacity(0.62),
                                    Color(red: 0.04, green: 0.45, blue: 0.68).opacity(0.72),
                                    Color(red: 0.03, green: 0.18, blue: 0.30).opacity(0.88),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Subtle rising bubbles inside the water column
                        if fillLevel > 0.25 {
                            ForEach(0..<bubbleSpecs.count, id: \.self) { idx in
                                let spec = bubbleSpecs[idx]
                                let cycle = ((elapsed + spec.delay).truncatingRemainder(dividingBy: spec.speed)) / spec.speed
                                let waterTopY = proxy.size.height * (1 - fillLevel)
                                let travelHeight = max(20, proxy.size.height - waterTopY)
                                let yPos = proxy.size.height - CGFloat(cycle) * travelHeight
                                let xDrift = sin(CGFloat(elapsed * 2.2) + CGFloat(idx)) * 4
                                let bubbleOpacity = sin(cycle * .pi) * 0.55

                                Circle()
                                    .fill(Color.white.opacity(bubbleOpacity))
                                    .frame(width: spec.size, height: spec.size)
                                    .position(
                                        x: proxy.size.width * spec.x + xDrift,
                                        y: yPos
                                    )
                            }
                        }
                    }
                }
                .ignoresSafeArea()
            }

            // Crisp dark scrim behind copy for guaranteed legibility on every Watch size
            RadialGradient(
                colors: [Color.black.opacity(0.45), Color.clear],
                center: .center,
                startRadius: 10,
                endRadius: 110
            )
            .ignoresSafeArea()

            // Foreground congrats content
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(Color.cyan.opacity(0.22))
                        .frame(width: 56, height: 56)
                        .scaleEffect(badgeRevealed ? 1.0 : 0.4)
                        .opacity(badgeRevealed ? 1.0 : 0.0)

                    Circle()
                        .strokeBorder(Color.cyan, lineWidth: 2.5)
                        .frame(width: 44, height: 44)
                        .scaleEffect(badgeRevealed ? 1.0 : 0.5)

                    Image(systemName: "drop.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.cyan)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white, .green)
                                .offset(x: 6, y: 4)
                        }
                        .scaleEffect(badgeRevealed ? 1.0 : 0.35)
                }
                .padding(.top, 4)

                VStack(spacing: 3) {
                    Text("DAILY GOAL HIT")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(.cyan)

                    Text("Hydrated!")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(WatchDesign.textPrimary)

                    Text("\(celebration.totalFormatted) / \(celebration.goalFormatted)")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(WatchDesign.textPrimary.opacity(0.88))
                }
                .opacity(textRevealed ? 1 : 0)
                .offset(y: textRevealed ? 0 : 10)

                Spacer(minLength: 4)

                Button {
                    WKInterfaceDevice.current().play(.click)
                    onDismiss()
                } label: {
                    Text("Nice!")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.cyan)
                        .clipShape(RoundedRectangle(cornerRadius: WatchDesign.compactRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .opacity(textRevealed ? 1 : 0)
                .scaleEffect(textRevealed ? 1 : 0.94)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .onAppear {
            startDate = Date()
            withAnimation(.easeOut(duration: 1.05)) {
                fillLevel = 0.66
            }
            withAnimation(.spring(response: 0.48, dampingFraction: 0.62).delay(0.28)) {
                badgeRevealed = true
            }
            withAnimation(.easeOut(duration: 0.35).delay(0.48)) {
                textRevealed = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(320))
                WKInterfaceDevice.current().play(.notification)
            }
        }
    }
}
