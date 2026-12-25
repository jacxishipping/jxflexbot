//
//  TimeFilterPanel.swift
//  Flexbot
//

import SwiftUI

struct TimeFilterPanel: View {
    @Environment(FlexbotModel.self) private var model

    var body: some View {
        FilterPanel {
            HStack(alignment: .firstTextBaseline) {
                Text("Start-time window")
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)

                Spacer()

                if !model.filters.isAllDay {
                    Button("Any time") {
                        withAnimation(.snappy(duration: 0.25)) {
                            model.filters.startMinutes = 0
                            model.filters.endMinutes = 1439
                        }
                    }
                    .font(.flexBody(13, weight: .bold))
                    .foregroundStyle(FlexbotTheme.amber)
                    .buttonStyle(.plain)
                    .accessibilityHint("Allows blocks with any start time.")
                }
            }

            Text(model.filters.timeWindowText)
                .font(.flexDisplay(28))
                .foregroundStyle(FlexbotTheme.ink)
                .fixedSize(horizontal: false, vertical: true)

            TimeWindowBar(
                startMinutes: model.filters.startMinutes,
                endMinutes: model.filters.endMinutes
            )

            VStack(spacing: 0) {
                timeRow(
                    title: "Earliest start",
                    selection: startBinding,
                    accessibilityLabel: "Earliest start time"
                )

                Divider()
                    .overlay(FlexbotTheme.hairline)
                    .padding(.vertical, 10)

                timeRow(
                    title: "Latest start",
                    selection: endBinding,
                    accessibilityLabel: "Latest start time"
                )
            }

            Text(footnote)
                .font(.flexBody(12))
                .foregroundStyle(model.filters.allowsOvernightWindow ? FlexbotTheme.amber : FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footnote: String {
        if model.filters.isAllDay {
            return "All start times are allowed. Set different times to narrow the window."
        }
        if model.filters.allowsOvernightWindow {
            return "This window runs overnight and ends the next day."
        }
        return "A block must start between these times to match."
    }

    private var startBinding: Binding<Date> {
        Binding(
            get: { FlexFormatters.date(fromMinutes: model.filters.startMinutes) },
            set: { model.filters.startMinutes = FlexFormatters.minutes(from: $0) }
        )
    }

    private var endBinding: Binding<Date> {
        Binding(
            get: { FlexFormatters.date(fromMinutes: model.filters.endMinutes) },
            set: { model.filters.endMinutes = FlexFormatters.minutes(from: $0) }
        )
    }

    private func timeRow(title: String, selection: Binding<Date>, accessibilityLabel: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.flexBody(14, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)

            Spacer(minLength: 8)

            DatePicker(title, selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(FlexbotTheme.amber)
                .accessibilityLabel(accessibilityLabel)
        }
    }
}
