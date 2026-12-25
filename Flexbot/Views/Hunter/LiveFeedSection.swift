//
//  LiveFeedSection.swift
//  Flexbot
//

import SwiftUI

struct LiveFeedSection: View {
    @Environment(FlexbotModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Live feed")
                    .font(.flexDisplay(24))
                    .foregroundStyle(FlexbotTheme.ink)

                Spacer()

                if model.isScanning {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(FlexbotTheme.amber)
                            .frame(width: 7, height: 7)
                        Text("Watching")
                            .font(.flexBody(12, weight: .semibold))
                            .foregroundStyle(FlexbotTheme.amber)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Watching for blocks")
                }
            }

            if model.feed.isEmpty {
                EmptyFeedView(isScanning: model.isScanning, scanInterval: model.scanInterval)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(model.feed) { item in
                        LiveOfferRow(
                            item: item,
                            isAccepting: model.acceptingOfferID == item.offer.offerId
                        )
                    }
                }
                .animation(.snappy(duration: 0.35), value: model.feed)
            }
        }
    }
}

private struct EmptyFeedView: View {
    let isScanning: Bool
    let scanInterval: TimeInterval

    private var message: String {
        if isScanning {
            return "Flexbot is checking every \(Int(scanInterval)) seconds. New blocks will show up here the moment they arrive."
        }
        return "Start a hunt and incoming blocks will appear here. Every offer shows whether it matched your filters or why it was skipped."
    }

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(FlexbotTheme.amber.opacity(0.12))
                    .frame(width: 54, height: 54)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.amber)
            }

            Text("No blocks in view yet")
                .font(.flexTitle(17, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)

            Text(message)
                .font(.flexBody(13))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 22)
        .background(
            FlexbotTheme.surfaceSoft.opacity(0.78),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(
                    FlexbotTheme.hairlineStrong,
                    style: StrokeStyle(lineWidth: 1, dash: [5, 5])
                )
        }
        .accessibilityElement(children: .combine)
    }
}
