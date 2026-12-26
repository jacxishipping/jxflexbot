//
//  SnoozeMenuButton.swift
//  Flexbot
//

import SwiftUI

struct SnoozeMenuButton: View {
    @Environment(FlexbotModel.self) private var model

    var body: some View {
        Menu {
            Button("Snooze for 15 minutes") {
                Task { await model.snooze(minutes: 15) }
            }
            Button("Snooze for 30 minutes") {
                Task { await model.snooze(minutes: 30) }
            }
            Button("Snooze for 60 minutes") {
                Task { await model.snooze(minutes: 60) }
            }
            if model.isSnoozed {
                Divider()
                Button("Cancel snooze") {
                    Task { await model.cancelSnooze() }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: model.isSnoozed ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 12, weight: .semibold))
                Text(model.isSnoozed ? "Snoozed" : "Snooze")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(model.isSnoozed ? FlexbotTheme.canvas : FlexbotTheme.ink)
            .background(
                model.isSnoozed ? FlexbotTheme.amber : FlexbotTheme.surfaceRaised,
                in: Capsule()
            )
            .overlay {
                Capsule().strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
            }
        }
        .accessibilityLabel(model.isSnoozed ? "Snooze active" : "Snooze scanning")
        .accessibilityHint("Pauses scanning for 15, 30 or 60 minutes.")
    }
}
