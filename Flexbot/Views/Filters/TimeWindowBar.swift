//
//  TimeWindowBar.swift
//  Flexbot
//

import SwiftUI

/// A compact visual of the selected start-time window across a 24-hour day.
struct TimeWindowBar: View {
    let startMinutes: Int
    let endMinutes: Int

    private struct Segment {
        let lower: Int
        let upper: Int
    }

    private var segments: [Segment] {
        if (startMinutes <= 0 && endMinutes >= 1439) || startMinutes == endMinutes {
            return [Segment(lower: 0, upper: 1440)]
        }
        if startMinutes < endMinutes {
            return [Segment(lower: startMinutes, upper: endMinutes)]
        }
        return [
            Segment(lower: startMinutes, upper: 1440),
            Segment(lower: 0, upper: endMinutes)
        ]
    }

    private var labels: [String] {
        [0, 360, 720, 1080, 1439].map { FlexFormatters.clockTime(minutes: $0) }
    }

    var body: some View {
        VStack(spacing: 7) {
            GeometryReader { proxy in
                let width = proxy.size.width

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(FlexbotTheme.surfaceRaised)
                        .frame(height: 20)

                    ForEach(1..<4, id: \.self) { index in
                        Rectangle()
                            .fill(FlexbotTheme.hairline)
                            .frame(width: 1, height: 12)
                            .offset(x: width * CGFloat(index) / 4, y: 4)
                    }

                    ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(FlexbotTheme.amber)
                            .frame(
                                width: max(6, width * CGFloat(segment.upper - segment.lower) / 1440),
                                height: 10
                            )
                            .offset(x: width * CGFloat(segment.lower) / 1440, y: 5)
                    }
                }
            }
            .frame(height: 20)

            HStack(spacing: 0) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    Text(label)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(FlexbotTheme.faintInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if index < labels.count - 1 {
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "Time window preview, \(FlexFormatters.clockTime(minutes: startMinutes)) to \(FlexFormatters.clockTime(minutes: endMinutes))"
        )
    }
}
