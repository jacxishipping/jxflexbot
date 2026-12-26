//
//  ActivityDetailView.swift
//  Flexbot
//

import SwiftUI

struct ActivityDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let record: ActivityRecord

    private var outcomeTint: Color {
        switch record.outcome {
        case .accepted: FlexbotTheme.mint
        case .matched: FlexbotTheme.amber
        case .skipped: FlexbotTheme.mutedInk
        case .failed: FlexbotTheme.coral
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header
                        detailsPanel
                        reasonPanel
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, FlexbotTheme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Block details")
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                StatusPill(
                    text: record.outcome.activityLabel,
                    systemImage: record.outcome.systemImage,
                    tint: outcomeTint,
                    filled: record.outcome == .accepted
                )
                Spacer(minLength: 8)
                Text(record.timestamp.formatted(date: .abbreviated, time: .shortened))
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.faintInk)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(record.offer.payText)
                    .font(.flexDisplay(36, weight: .bold))
                    .foregroundStyle(FlexbotTheme.ink)
                    .monospacedDigit()
                Text("\(record.offer.hourlyRateText) · \(FlexFormatters.duration(minutes: record.offer.durationMinutes)) block")
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var detailsPanel: some View {
        FilterPanel {
            Text("Block details")
                .font(.flexTitle(16, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)

            VStack(spacing: 12) {
                DetailRow(
                    icon: "dollarsign.circle.fill",
                    label: "Pay",
                    value: "\(record.offer.payText) · \(record.offer.hourlyRateText)"
                )
                Divider().overlay(FlexbotTheme.hairline)
                DetailRow(
                    icon: "clock.fill",
                    label: "Duration",
                    value: FlexFormatters.duration(minutes: record.offer.durationMinutes)
                )
                Divider().overlay(FlexbotTheme.hairline)
                DetailRow(
                    icon: "building.2.fill",
                    label: "Warehouse",
                    value: record.offer.warehouseName
                )
                if let detail = record.offer.locationDetail?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !detail.isEmpty {
                    Divider().overlay(FlexbotTheme.hairline)
                    DetailRow(
                        icon: "mappin.and.ellipse",
                        label: "Location",
                        value: detail
                    )
                }
                Divider().overlay(FlexbotTheme.hairline)
                DetailRow(
                    icon: "calendar",
                    label: "Start",
                    value: record.offer.fullDateText
                )
                Divider().overlay(FlexbotTheme.hairline)
                DetailRow(
                    icon: record.offer.source == .demo ? "sparkles" : "antenna.radiowaves.left.and.right",
                    label: "Source",
                    value: record.isFromWorker ? "\(record.offer.source.label) · Cloud worker" : record.offer.source.label
                )
                if record.offer.isSurge {
                    Divider().overlay(FlexbotTheme.hairline)
                    DetailRow(
                        icon: "bolt.fill",
                        label: "Surge",
                        value: "Surge pricing applied"
                    )
                }
            }
        }
    }

    private var reasonPanel: some View {
        FilterPanel {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: record.outcome.systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(outcomeTint)
                Text(record.outcome.activityReasonTitle)
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
            }

            Text(record.reason)
                .font(.flexBody(15, weight: .medium))
                .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    outcomeTint.opacity(0.1),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(outcomeTint.opacity(0.22), lineWidth: 1)
                }

            Text(record.timestamp.formatted(date: .abbreviated, time: .shortened))
                .font(.flexBody(12))
                .foregroundStyle(FlexbotTheme.faintInk)
        }
    }
}

private struct DetailRow: View {
    let icon: String
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.amber)
                .frame(width: 22)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.flexBody(11, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                Text(value)
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}
