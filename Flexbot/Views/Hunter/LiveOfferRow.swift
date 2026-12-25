//
//  LiveOfferRow.swift
//  Flexbot
//

import SwiftUI

struct LiveOfferRow: View {
    let item: FeedItem
    let isAccepting: Bool

    private var tint: Color {
        switch item.outcome {
        case .accepted: FlexbotTheme.mint
        case .matched: FlexbotTheme.amber
        case .skipped: FlexbotTheme.mutedInk
        case .failed: FlexbotTheme.coral
        }
    }

    private var stroke: Color {
        switch item.outcome {
        case .accepted: FlexbotTheme.mint.opacity(0.4)
        case .matched: FlexbotTheme.amber.opacity(0.3)
        case .skipped: FlexbotTheme.hairline
        case .failed: FlexbotTheme.coral.opacity(0.36)
        }
    }

    private var payColor: Color {
        item.outcome == .skipped ? FlexbotTheme.ink.opacity(0.76) : FlexbotTheme.ink
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Text(item.offer.payText)
                    .font(.flexDisplay(30))
                    .foregroundStyle(payColor)
                    .monospacedDigit()

                Text(item.offer.hourlyRateText)
                    .font(.flexBody(13, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                Spacer(minLength: 6)

                OutcomeBadge(outcome: item.outcome, isAccepting: isAccepting, tint: tint)
                    .layoutPriority(1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.offer.dateText)
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 6)

                Text(FlexFormatters.duration(minutes: item.offer.durationMinutes))
                    .font(.flexBody(12, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
            }

            HStack(spacing: 7) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)

                Text(item.offer.locationText)
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if item.offer.isSurge {
                    Text("Surge")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .foregroundStyle(FlexbotTheme.amber)
                        .background(FlexbotTheme.amber.opacity(0.14), in: Capsule())
                }
            }

            HStack(alignment: .top, spacing: 7) {
                Image(systemName: statusIcon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                    .padding(.top, 1)

                Text(statusText)
                    .font(.flexBody(13, weight: .medium))
                    .foregroundStyle(tint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(FlexbotTheme.surface)
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(tint.opacity(item.outcome == .accepted ? 0.09 : 0.04))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(stroke, lineWidth: 1)
        }
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(tint)
                .frame(width: 4)
                .padding(.vertical, 14)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var statusIcon: String {
        isAccepting ? "lock.fill" : item.outcome.systemImage
    }

    private var statusText: String {
        isAccepting ? "Sending the accept now…" : item.reason
    }

    private var accessibilityText: String {
        let base = item.accessibilityLabel
        return isAccepting ? "\(base) Sending the accept now." : base
    }
}

private struct OutcomeBadge: View {
    let outcome: OfferOutcome
    let isAccepting: Bool
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            if isAccepting {
                ProgressView()
                    .controlSize(.mini)
                    .tint(FlexbotTheme.amber)
                Text("Securing")
            } else {
                Image(systemName: outcome.systemImage)
                Text(outcome.label)
            }
        }
        .font(.system(size: 11, weight: .bold, design: .rounded))
        .foregroundStyle(isAccepting ? FlexbotTheme.amber : tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background((isAccepting ? FlexbotTheme.amber : tint).opacity(0.14), in: Capsule())
        .fixedSize(horizontal: true, vertical: true)
    }
}
