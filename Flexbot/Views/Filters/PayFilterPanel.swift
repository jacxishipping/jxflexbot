//
//  PayFilterPanel.swift
//  Flexbot
//

import SwiftUI

struct PayFilterPanel: View {
    @Environment(FlexbotModel.self) private var model

    var body: some View {
        @Bindable var model = model

        FilterPanel {
            HStack(alignment: .firstTextBaseline) {
                Text("Minimum pay")
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Spacer()
                Text("per block")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
            }

            HStack(spacing: 14) {
                StepButton(systemImage: "minus", accessibilityLabel: "Decrease minimum pay") {
                    adjust(by: -5)
                }
                .disabled(model.filters.minPay <= 0)
                .opacity(model.filters.minPay <= 0 ? 0.4 : 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(model.filters.minPayText)
                        .font(.flexDisplay(46))
                        .foregroundStyle(FlexbotTheme.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy(duration: 0.2), value: model.filters.minPay)

                    Text(model.filters.minPay == 0 ? "Any pay" : "or more per block")
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                }

                Spacer(minLength: 6)

                StepButton(systemImage: "plus", accessibilityLabel: "Increase minimum pay") {
                    adjust(by: 5)
                }
                .disabled(model.filters.minPay >= 500)
                .opacity(model.filters.minPay >= 500 ? 0.4 : 1)
            }

            VStack(spacing: 6) {
                Slider(value: $model.filters.minPay, in: 0...500, step: 5)
                    .tint(FlexbotTheme.amber)
                    .accessibilityLabel("Minimum pay per block")
                    .accessibilityValue(model.filters.minPayText)

                HStack {
                    Text("$0")
                    Spacer()
                    Text("$500")
                }
                .font(.flexBody(11, weight: .medium))
                .foregroundStyle(FlexbotTheme.faintInk)
            }

            Text("Flexbot skips any block that pays less than this total.")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func adjust(by delta: Double) {
        let newValue = min(max(model.filters.minPay + delta, 0), 500)
        withAnimation(.snappy(duration: 0.2)) {
            model.filters.minPay = newValue
        }
    }
}
