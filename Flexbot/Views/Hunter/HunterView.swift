//
//  HunterView.swift
//  Flexbot
//

import SwiftUI

struct HunterView: View {
    @Environment(FlexbotModel.self) private var model
    let onOpenFilters: () -> Void

    @State private var showSettings = false
    @State private var showHistory = false

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                ScrollView {
                    VStack(spacing: 18) {
                        if model.isCloudWorkerActive {
                            CloudWorkerConsoleView(
                                onOpenSettings: { showSettings = true },
                                onOpenFilters: onOpenFilters
                            )
                        } else {
                            ScannerConsoleView(
                                onOpenSettings: { showSettings = true },
                                onOpenFilters: onOpenFilters
                            )
                        }

                        if let latest = model.lastAcceptedBlock {
                            LatestAcceptedCard(block: latest) {
                                showHistory = true
                            }
                        }

                        if !model.isCloudWorkerActive {
                            LiveFeedSection()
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
            .navigationTitle("Flexbot")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FlexbotTheme.amber)
                        Text("Flexbot")
                            .font(.flexDisplay(19, weight: .bold))
                            .foregroundStyle(FlexbotTheme.ink)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Flexbot")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $showSettings) {
                AccountView()
            }
            .sheet(isPresented: $showHistory) {
                AcceptedHistoryView()
            }
        }
    }
}

private struct LatestAcceptedCard: View {
    let block: AcceptedBlock
    let onOpenHistory: () -> Void

    var body: some View {
        Button(action: onOpenHistory) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Latest secured block")
                        .font(.flexBody(12, weight: .semibold))
                    Spacer(minLength: 8)
                    Text(block.offer.source.label)
                        .font(.flexBody(11, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.faintInk)
                }
                .foregroundStyle(FlexbotTheme.mint)

                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Text(block.offer.payText)
                        .font(.flexDisplay(30))
                        .foregroundStyle(FlexbotTheme.ink)
                        .monospacedDigit()
                    Text(block.offer.hourlyRateText)
                        .font(.flexBody(13, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                    Spacer(minLength: 6)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                }

                Text(block.offer.fullDateText)
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)

                Text(block.offer.locationText)
                    .font(.flexBody(13))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(block.acceptedAtText)
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.faintInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .flexPanel(cornerRadius: 22, stroke: FlexbotTheme.mint.opacity(0.22))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens accepted block history")
    }
}
