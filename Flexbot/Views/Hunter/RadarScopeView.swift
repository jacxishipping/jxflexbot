//
//  RadarScopeView.swift
//  Flexbot
//

import SwiftUI

/// The signature scanner scope: a quiet radar that sweeps only while hunting.
struct RadarScopeView: View {
    let isScanning: Bool
    let isAccepting: Bool
    let hasSecured: Bool
    let lastScanAt: Date?
    let nextScanAt: Date?
    let accent: Color

    private let diameter: CGFloat = 214

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isScanning && !isAccepting)) { timeline in
            let now = timeline.date
            let sweep = sweepAngle(at: now)
            let progress = progress(at: now)
            let pulse = pulseScale(at: now)

            ZStack {
                Circle()
                    .fill(FlexbotTheme.surfaceSoft)

                Circle()
                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)

                Circle()
                    .stroke(FlexbotTheme.hairline.opacity(0.9), lineWidth: 1)
                    .frame(width: diameter * 0.66, height: diameter * 0.66)

                Circle()
                    .stroke(FlexbotTheme.hairline.opacity(0.9), lineWidth: 1)
                    .frame(width: diameter * 0.34, height: diameter * 0.34)

                Rectangle()
                    .fill(FlexbotTheme.hairline.opacity(0.85))
                    .frame(width: 1, height: diameter * 0.84)

                Rectangle()
                    .fill(FlexbotTheme.hairline.opacity(0.85))
                    .frame(width: diameter * 0.84, height: 1)

                blips(now: now)

                if progress > 0 {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(
                            hasSecured ? FlexbotTheme.mint : accent,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .padding(2)
                }

                if isScanning || isAccepting {
                    sweepLayer
                        .rotationEffect(.degrees(sweep))
                        .shadow(color: accent.opacity(0.5), radius: 8)
                }

                ZStack {
                    Circle()
                        .fill(FlexbotTheme.surface)
                        .frame(width: 74, height: 74)
                        .overlay {
                            Circle()
                                .strokeBorder(centerTint.opacity(0.34), lineWidth: 1)
                        }

                    Image(systemName: centerSymbol)
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(centerTint)
                }
                .scaleEffect(pulse)
            }
            .frame(width: diameter, height: diameter)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    private var centerSymbol: String {
        if hasSecured {
            return "checkmark"
        }
        if isAccepting {
            return "lock.fill"
        }
        return isScanning ? "dot.radiowaves.left.and.right" : "shippingbox.fill"
    }

    private var centerTint: Color {
        if hasSecured {
            return FlexbotTheme.mint
        }
        if isAccepting {
            return FlexbotTheme.amber
        }
        return isScanning ? accent : FlexbotTheme.amber
    }

    private var sweepLayer: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { index in
                Rectangle()
                    .fill(accent.opacity(0.62 - Double(index) * 0.15))
                    .frame(width: 1.5, height: diameter * 0.31)
                    .offset(y: -diameter * 0.155)
                    .rotationEffect(.degrees(Double(index) * -11))
            }

            Circle()
                .fill(accent)
                .frame(width: 8, height: 8)
                .offset(y: -diameter * 0.36)
        }
    }

    private func blips(now: Date) -> some View {
        let angles: [Double] = [-48, 32, 108, 176, 238, 304]
        let radii: [CGFloat] = [0.29, 0.22, 0.36, 0.27, 0.18, 0.32]

        return ForEach(Array(angles.enumerated()), id: \.offset) { index, angle in
            let radians = angle * .pi / 180
            let distance = diameter * radii[index]
            let wave = isScanning ? 0.55 + 0.35 * sin(now.timeIntervalSinceReferenceDate * 2.4 + Double(index)) : 0.32

            Circle()
                .fill(index.isMultiple(of: 2) ? accent : FlexbotTheme.mint)
                .frame(width: 5, height: 5)
                .offset(x: cos(radians) * distance, y: sin(radians) * distance)
                .opacity(wave)
        }
    }

    private func sweepAngle(at date: Date) -> Double {
        guard isScanning || isAccepting else { return 0 }
        let seconds = date.timeIntervalSinceReferenceDate
        return (seconds.truncatingRemainder(dividingBy: 3.6) / 3.6) * 360
    }

    private func progress(at date: Date) -> Double {
        if hasSecured {
            return 1
        }
        guard isScanning, let lastScanAt, let nextScanAt else {
            return 0
        }
        let total = nextScanAt.timeIntervalSince(lastScanAt)
        guard total > 0 else { return 0 }
        return min(max(date.timeIntervalSince(lastScanAt) / total, 0), 1)
    }

    private func pulseScale(at date: Date) -> Double {
        if isAccepting {
            return 1 + 0.035 * sin(date.timeIntervalSinceReferenceDate * 9)
        }
        if isScanning {
            return 1 + 0.018 * sin(date.timeIntervalSinceReferenceDate * 3.4)
        }
        return 1
    }
}
