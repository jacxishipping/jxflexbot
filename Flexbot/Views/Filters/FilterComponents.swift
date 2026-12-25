//
//  FilterComponents.swift
//  Flexbot
//

import SwiftUI

struct FilterPanel<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flexPanel(cornerRadius: 24)
    }
}

struct StepButton: View {
    let systemImage: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 42, height: 42)
                .foregroundStyle(FlexbotTheme.ink)
                .background(FlexbotTheme.surfaceRaised, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}
