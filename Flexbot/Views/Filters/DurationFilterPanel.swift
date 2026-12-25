//
//  DurationFilterPanel.swift
//  Flexbot
//

import SwiftUI

struct DurationFilterPanel: View {
    @Environment(FlexbotModel.self) private var model

    var body: some View {
        FilterPanel {
            HStack(alignment: .firstTextBaseline) {
                Text("Minimum block length")
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Spacer()
                Text("per block")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
            }

            HStack(spacing: 14) {
                StepButton(systemImage: "minus", accessibilityLabel: "Decrease minimum block length") {
                    adjust(by: -30)
                }
                .disabled(model.filters.minDurationMinutes <= 60)
                .opacity(model.filters.minDurationMinutes <= 60 ? 0.4 : 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.filters.durationText)
                        .font(.flexDisplay(46))
                        .foregroundStyle(FlexbotTheme.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.2), value: model.filters.minDurationMinutes)

                    Text("or longer")
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                }

                Spacer(minLength: 6)

                StepButton(systemImage: "plus", accessibilityLabel: "Increase minimum block length") {
                    adjust(by: 30)
                }
                .disabled(model.filters.minDurationMinutes >= 480)
                .opacity(model.filters.minDurationMinutes >= 480 ? 0.4 : 1)
            }

            VStack(spacing: 6) {
                Slider(value: durationBinding, in: 60...480, step: 30)
                    .tint(FlexbotTheme.amber)
                    .accessibilityLabel("Minimum block length")
                    .accessibilityValue(model.filters.durationText)

                HStack {
                    Text("1h")
                    Spacer()
                    Text("8h")
                }
                .font(.flexBody(11, weight: .medium))
                .foregroundStyle(FlexbotTheme.faintInk)
            }

            Text("Blocks shorter than this are skipped.")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var durationBinding: Binding<Double> {
        Binding(
            get: { Double(model.filters.minDurationMinutes) },
            set: { model.filters.minDurationMinutes = Int($0.rounded()) }
        )
    }

    private func adjust(by delta: Int) {
        let newValue = min(max(model.filters.minDurationMinutes + delta, 60), 480)
        withAnimation(.snappy(duration: 0.2)) {
            model.filters.minDurationMinutes = newValue
        }
    }
}
