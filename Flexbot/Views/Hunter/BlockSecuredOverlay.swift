//
//  BlockSecuredOverlay.swift
//  Flexbot
//

import SwiftUI

/// The single celebratory moment in Flexbot: a matching block was accepted.
struct BlockSecuredOverlay: View {
    let block: AcceptedBlock
    let onDone: () -> Void

    @State private var hasAppeared = false
    @AccessibilityFocusState private var titleIsFocused: Bool

    private var offer: BlockOffer { block.offer }

    var body: some View {
        ZStack {
            Color.black.opacity(0.72)
                .ignoresSafeArea()

            ViewThatFits(in: .vertical) {
                card

                ScrollView {
                    card
                        .padding(.vertical, 20)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: 380)
            .padding(.horizontal, 22)
            .scaleEffect(hasAppeared ? 1 : 0.94)
            .opacity(hasAppeared ? 1 : 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDone)
        .onAppear {
            withAnimation(.spring(duration: 0.5, bounce: 0.22)) {
                hasAppeared = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                titleIsFocused = true
            }
        }
    }

    private var card: some View {
        VStack(spacing: 0) {
            emblem

            StatusPill(
                text: offer.source.label,
                systemImage: offer.source == .demo ? "sparkles" : "antenna.radiowaves.left.and.right",
                tint: offer.source == .demo ? FlexbotTheme.amber : FlexbotTheme.mint
            )
            .padding(.top, 16)

            Text("You got the block.")
                .font(.flexDisplay(32))
                .foregroundStyle(FlexbotTheme.ink)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
                .accessibilityFocused($titleIsFocused)

            Text("Flexbot accepted the first block that matched every filter.")
                .font(.flexBody(14))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 7)

            VStack(spacing: 2) {
                Text(offer.payText)
                    .font(.flexDisplay(56))
                    .foregroundStyle(FlexbotTheme.ink)
                    .monospacedDigit()
                Text(offer.hourlyRateText)
                    .font(.flexBody(15, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mint)
            }
            .padding(.top, 18)

            Divider()
                .overlay(FlexbotTheme.hairline)
                .padding(.vertical, 18)

            VStack(spacing: 16) {
                detailRow(
                    systemImage: "calendar",
                    label: "When",
                    value: offer.fullDateText
                )
                detailRow(
                    systemImage: "mappin.and.ellipse",
                    label: "Location",
                    value: offer.locationText
                )
                detailRow(
                    systemImage: "clock",
                    label: "Length",
                    value: FlexFormatters.duration(minutes: offer.durationMinutes)
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("Done", action: onDone)
                .buttonStyle(FlexPrimaryButtonStyle(tint: FlexbotTheme.amber))
                .padding(.top, 22)

            Text("Start another hunt whenever you're ready.")
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
                .padding(.top, 12)
        }
        .padding(24)
        .flexPanel(cornerRadius: 32, fill: FlexbotTheme.surface, stroke: FlexbotTheme.mint.opacity(0.32))
        .shadow(color: FlexbotTheme.mint.opacity(0.16), radius: 28, y: 12)
    }

    private var emblem: some View {
        ZStack {
            Circle()
                .fill(FlexbotTheme.mint.opacity(0.12))
                .frame(width: 104, height: 104)
            Circle()
                .fill(FlexbotTheme.surfaceRaised)
                .frame(width: 82, height: 82)
                .overlay {
                    Circle()
                        .strokeBorder(FlexbotTheme.mint.opacity(0.4), lineWidth: 1)
                }
            Image(systemName: "checkmark")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(FlexbotTheme.mint)
        }
        .scaleEffect(hasAppeared ? 1 : 0.72)
        .opacity(hasAppeared ? 1 : 0)
        .shadow(color: FlexbotTheme.mint.opacity(0.28), radius: 18)
        .accessibilityHidden(true)
    }

    private func detailRow(systemImage: String, label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(FlexbotTheme.amber)
                .frame(width: 24)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.flexBody(11, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                Text(value)
                    .font(.flexBody(15, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
