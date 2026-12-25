//
//  FlexbotTheme.swift
//  Flexbot
//
//  The visual language for Flexbot's night-dispatch console.
//

import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

enum FlexbotTheme {
    static let canvas = Color(hex: 0x08101F)
    static let surface = Color(hex: 0x111B33)
    static let surfaceRaised = Color(hex: 0x192746)
    static let surfaceSoft = Color(hex: 0x0D162A)

    static let ink = Color(hex: 0xF4F1EA)
    static let mutedInk = Color(hex: 0x96A3C0)
    static let faintInk = Color(hex: 0x8491AE)

    static let amber = Color(hex: 0xFFB454)
    static let mint = Color(hex: 0x5FE3B5)
    static let coral = Color(hex: 0xFF7A6B)

    static let hairline = Color.white.opacity(0.09)
    static let hairlineStrong = Color.white.opacity(0.16)

    static let pagePadding: CGFloat = 20
    static let panelCorner: CGFloat = 26
}

extension Font {
    static func flexDisplay(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static func flexTitle(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func flexBody(_ size: CGFloat = 15, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
}

private struct FlexPanelModifier: ViewModifier {
    let cornerRadius: CGFloat
    let fill: Color
    let stroke: Color

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(stroke, lineWidth: 1)
            }
    }
}

extension View {
    func flexPanel(
        cornerRadius: CGFloat = FlexbotTheme.panelCorner,
        fill: Color = FlexbotTheme.surface,
        stroke: Color = FlexbotTheme.hairline
    ) -> some View {
        modifier(FlexPanelModifier(cornerRadius: cornerRadius, fill: fill, stroke: stroke))
    }
}

/// A quiet dotted field that sits behind every screen.
struct FlexbotBackground: View {
    var body: some View {
        ZStack {
            FlexbotTheme.canvas
                .ignoresSafeArea()

            Canvas { context, size in
                let spacing: CGFloat = 28
                var x: CGFloat = spacing / 2
                while x < size.width {
                    var y: CGFloat = spacing / 2
                    while y < size.height {
                        let dot = Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6))
                        context.fill(dot, with: .color(FlexbotTheme.ink.opacity(0.055)))
                        y += spacing
                    }
                    x += spacing
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}

struct StatusPill: View {
    let text: String
    let systemImage: String
    let tint: Color
    var filled: Bool = false

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(filled ? FlexbotTheme.canvas : tint)
            .background(filled ? tint : tint.opacity(0.14), in: Capsule())
            .overlay {
                if !filled {
                    Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 1)
                }
            }
            .accessibilityElement(children: .combine)
    }
}

struct FlexPrimaryButtonStyle: ButtonStyle {
    var tint: Color = FlexbotTheme.amber
    var foreground: Color = FlexbotTheme.canvas

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 17)
            .foregroundStyle(foreground)
            .background(tint, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(configuration.isPressed ? 0.84 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct FlexSecondaryButtonStyle: ButtonStyle {
    var tint: Color = FlexbotTheme.ink

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .foregroundStyle(tint)
            .background(FlexbotTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

struct FlexChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(FlexbotTheme.ink)
            .background(FlexbotTheme.surfaceRaised, in: Capsule())
            .overlay {
                Capsule().strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}
