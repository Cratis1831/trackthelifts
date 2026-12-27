//
//  HydrationGoalCelebrationView.swift
//  TrackTheLifts
//

import SwiftUI

struct HydrationGoalCelebration: Equatable, Identifiable {
    let id = UUID()
    let totalFormatted: String
    let goalFormatted: String
}

/// Pure SwiftUI sine-wave `Shape` that rises smoothly from the bottom of the screen to
/// `fillLevel` while undulating continuously with `phase`.
struct HydrationWaveShape: Shape {
    var phase: CGFloat
    var amplitude: CGFloat
    var fillLevel: CGFloat
    var frequency: CGFloat = 1.45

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

/// Full-screen ForgeLyte celebration presented when the user crosses their daily hydration
/// target on iPhone — matching the Apple Watch rising wavy water celebration.
struct HydrationGoalCelebrationView: View {
    let celebration: HydrationGoalCelebration
    let onDismiss: () -> Void

    @State private var fillLevel: CGFloat = 0.0
    @State private var badgeRevealed = false
    @State private var textRevealed = false
    @State private var startDate = Date()

    private let waterTint = ProFeature.hydrationTracking.iconColor

    private let bubbleSpecs: [(x: CGFloat, size: CGFloat, speed: Double, delay: Double)] = [
        (0.12, 8, 3.0, 0.0),
        (0.24, 5, 2.4, 0.4),
        (0.38, 9, 3.3, 0.2),
        (0.54, 6, 2.7, 0.6),
        (0.68, 10, 3.5, 0.1),
        (0.81, 6, 2.6, 0.5),
        (0.90, 7, 2.9, 0.3),
        (0.46, 4.5, 2.2, 0.8),
    ]

    var body: some View {
        ZStack {
            Color.appCanvas.ignoresSafeArea()
            PrecisionGridBackground()
                .ignoresSafeArea()

            // Continuous 60fps dual-layer rising cyan waves + drifting micro-bubbles
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
                let elapsed = context.date.timeIntervalSince(startDate)
                let frontPhase = CGFloat(elapsed * 2.8)
                let backPhase = CGFloat(-elapsed * 2.0 + 1.5)

                GeometryReader { proxy in
                    ZStack {
                        // Back deeper wave
                        HydrationWaveShape(
                            phase: backPhase,
                            amplitude: 16,
                            fillLevel: fillLevel * 1.04,
                            frequency: 1.25
                        )
                        .fill(
                            LinearGradient(
                                colors: [
                                    waterTint.opacity(0.28),
                                    Color(red: 0.02, green: 0.28, blue: 0.46).opacity(0.44),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Front luminous wave
                        HydrationWaveShape(
                            phase: frontPhase,
                            amplitude: 12,
                            fillLevel: fillLevel,
                            frequency: 1.55
                        )
                        .fill(
                            LinearGradient(
                                colors: [
                                    waterTint.opacity(0.58),
                                    Color(red: 0.04, green: 0.42, blue: 0.66).opacity(0.72),
                                    Color(red: 0.03, green: 0.14, blue: 0.24).opacity(0.92),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        // Subtle rising bubbles
                        if fillLevel > 0.25 {
                            ForEach(0..<bubbleSpecs.count, id: \.self) { idx in
                                let spec = bubbleSpecs[idx]
                                let cycle = ((elapsed + spec.delay).truncatingRemainder(dividingBy: spec.speed)) / spec.speed
                                let waterTopY = proxy.size.height * (1 - fillLevel)
                                let travelHeight = max(40, proxy.size.height - waterTopY)
                                let yPos = proxy.size.height - CGFloat(cycle) * travelHeight
                                let xDrift = sin(CGFloat(elapsed * 2.0) + CGFloat(idx)) * 8
                                let bubbleOpacity = sin(cycle * .pi) * 0.48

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

            // Soft vignette behind center copy for crisp legibility
            RadialGradient(
                colors: [Color.black.opacity(0.46), Color.clear],
                center: .center,
                startRadius: 20,
                endRadius: 240
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                // Glowing drop + checkmark seal
                ZStack {
                    Circle()
                        .fill(waterTint.opacity(0.20))
                        .frame(width: 112, height: 112)
                        .scaleEffect(badgeRevealed ? 1.0 : 0.4)
                        .opacity(badgeRevealed ? 1.0 : 0.0)

                    Circle()
                        .strokeBorder(waterTint, lineWidth: 3.5)
                        .frame(width: 86, height: 86)
                        .scaleEffect(badgeRevealed ? 1.0 : 0.5)

                    Image(systemName: "drop.fill")
                        .font(.system(size: 38, weight: .bold))
                        .foregroundStyle(waterTint)
                        .overlay(alignment: .bottomTrailing) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(.white, .green)
                                .offset(x: 10, y: 6)
                        }
                        .scaleEffect(badgeRevealed ? 1.0 : 0.35)
                }

                VStack(spacing: 10) {
                    Text("DAILY GOAL HIT")
                        .font(.appUtility)
                        .tracking(1.6)
                        .foregroundStyle(waterTint)

                    Text("Hydrated!")
                        .font(.system(size: 34, weight: .bold))
                        .foregroundStyle(Color.appTextPrimary)

                    Text("You hit your daily water intake target.")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.appTextPrimary.opacity(0.82))
                        .multilineTextAlignment(.center)

                    HStack(spacing: 8) {
                        Image(systemName: "drop.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(waterTint)
                        Text("\(celebration.totalFormatted) / \(celebration.goalFormatted)")
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color.appTextPrimary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.appSurface.opacity(0.88))
                    .clipShape(Capsule())
                    .overlay {
                        Capsule()
                            .strokeBorder(waterTint.opacity(0.45), lineWidth: 1)
                    }
                    .padding(.top, 6)
                }
                .opacity(textRevealed ? 1 : 0)
                .offset(y: textRevealed ? 0 : 14)

                Spacer()

                Button {
                    Haptics.impact(.light)
                    onDismiss()
                } label: {
                    Text("Nice!")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(waterTint)
                        .clipShape(RoundedRectangle(cornerRadius: AppDesign.compactRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .opacity(textRevealed ? 1 : 0)
                .scaleEffect(textRevealed ? 1 : 0.96)
                .padding(.horizontal, 24)
                .padding(.bottom, 28)
            }
            .padding(.horizontal, 20)
        }
        .onAppear {
            startDate = Date()
            withAnimation(.easeOut(duration: 1.1)) {
                fillLevel = 0.62
            }
            withAnimation(.spring(response: 0.48, dampingFraction: 0.62).delay(0.24)) {
                badgeRevealed = true
            }
            withAnimation(.easeOut(duration: 0.36).delay(0.42)) {
                textRevealed = true
            }
        }
    }
}
