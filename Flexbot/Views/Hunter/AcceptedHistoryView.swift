//
//  AcceptedHistoryView.swift
//  Flexbot
//

import SwiftUI

struct AcceptedHistoryView: View {
    @Environment(FlexbotModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                if model.acceptedBlocks.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(model.acceptedBlocks) { block in
                                AcceptedHistoryRow(block: block)
                            }
                        }
                        .frame(maxWidth: 620)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, FlexbotTheme.pagePadding)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .navigationTitle("Accepted blocks")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.flexBody(15, weight: .semibold))
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(FlexbotTheme.mint.opacity(0.12))
                    .frame(width: 74, height: 74)
                Image(systemName: "checkmark.seal")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mint)
            }

            Text("Nothing secured yet")
                .font(.flexDisplay(26))
                .foregroundStyle(FlexbotTheme.ink)

            Text("Blocks Flexbot accepts for you will be saved here, with their pay, time and location.")
                .font(.flexBody(14))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 300)
        }
        .padding(.horizontal, 28)
        .accessibilityElement(children: .combine)
    }
}

private struct AcceptedHistoryRow: View {
    let block: AcceptedBlock

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(block.offer.payText)
                    .font(.flexDisplay(30))
                    .foregroundStyle(FlexbotTheme.ink)
                    .monospacedDigit()
                Text(block.offer.hourlyRateText)
                    .font(.flexBody(13, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                Spacer(minLength: 6)
                StatusPill(
                    text: "Secured",
                    systemImage: "checkmark.seal.fill",
                    tint: FlexbotTheme.mint
                )
            }

            Text(block.offer.fullDateText)
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 7) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 12, weight: .semibold))
                Text(block.offer.locationText)
                    .lineLimit(2)
            }
            .font(.flexBody(13))
            .foregroundStyle(FlexbotTheme.mutedInk)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(FlexFormatters.duration(minutes: block.offer.durationMinutes))
                    Text("·")
                    Text(block.offer.source.label)
                }
                .font(.flexBody(12, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)

                Text(block.acceptedAtText)
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.faintInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .flexPanel(cornerRadius: 22, stroke: FlexbotTheme.mint.opacity(0.18))
        .accessibilityElement(children: .combine)
    }
}
