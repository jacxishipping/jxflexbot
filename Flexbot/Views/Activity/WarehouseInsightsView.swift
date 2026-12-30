//
//  WarehouseInsightsView.swift
//  Flexbot
//

import SwiftUI

struct WarehouseInsightsView: View {
    @Environment(FlexbotModel.self) private var model

    @State private var period: InsightsPeriod = .thisWeek
    @State private var expandedWarehouseID: String?
    @State private var selectedRecord: ActivityRecord?
    @State private var showMap = false

    private var insights: [WarehouseInsight] {
        WarehouseInsightsCalculator.insights(
            records: model.activityRecords,
            period: period
        )
    }

    var body: some View {
        ZStack {
            FlexbotBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Compare warehouse performance over the selected period.")
                        .font(.flexBody(14))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)

                    periodSelector

                    if model.activityRecords.isEmpty {
                        emptyState(
                            title: "No warehouse insights yet",
                            message: "Once Flexbot sees blocks, you'll be able to compare how each warehouse performs here."
                        )
                    } else if insights.isEmpty {
                        emptyState(
                            title: "No blocks in this period",
                            message: "Try Today, This week or Last 30 days to see warehouse performance from another period."
                        )
                    } else {
                        rankedCaption
                        LazyVStack(spacing: 12) {
                            ForEach(Array(insights.enumerated()), id: \.element.id) { index, insight in
                                let isExpanded = expandedWarehouseID == insight.warehouseId
                                WarehouseInsightCard(
                                    rank: index + 1,
                                    insight: insight,
                                    recentBlocks: isExpanded
                                        ? WarehouseInsightsCalculator.recentBlocks(
                                            warehouseId: insight.warehouseId,
                                            records: model.activityRecords,
                                            period: period
                                        )
                                        : [],
                                    isExpanded: isExpanded,
                                    onToggle: {
                                        withAnimation(.snappy(duration: 0.25)) {
                                            expandedWarehouseID = isExpanded ? nil : insight.warehouseId
                                        }
                                    },
                                    onOpenBlock: { record in
                                        selectedRecord = record
                                    }
                                )
                            }
                        }
                        .animation(.snappy(duration: 0.25), value: period)
                        .animation(.snappy(duration: 0.25), value: expandedWarehouseID)
                    }
                }
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, FlexbotTheme.pagePadding)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle("Warehouse insights")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showMap = true
                } label: {
                    Image(systemName: "map")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                }
                .accessibilityLabel("Open warehouse map")
                .accessibilityHint("Shows warehouse and accepted block locations on a map.")
            }
        }
        .sheet(item: $selectedRecord) { record in
            ActivityDetailView(record: record)
        }
        .navigationDestination(isPresented: $showMap) {
            WarehouseMapView(period: period)
        }
    }

    private var periodSelector: some View {
        HStack(spacing: 6) {
            ForEach(InsightsPeriod.allCases) { option in
                Button {
                    withAnimation(.snappy(duration: 0.22)) {
                        period = option
                        expandedWarehouseID = nil
                    }
                } label: {
                    Text(option.title)
                        .font(.flexBody(13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .foregroundStyle(
                            period == option ? FlexbotTheme.canvas : FlexbotTheme.mutedInk
                        )
                        .background(
                            period == option ? FlexbotTheme.amber : Color.clear,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(period == option ? .isSelected : [])
            }
        }
        .padding(4)
        .background(
            FlexbotTheme.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
        }
    }

    private var rankedCaption: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("\(insights.count) \(insights.count == 1 ? "warehouse" : "warehouses")")
                .font(.flexBody(12, weight: .semibold))
                .foregroundStyle(FlexbotTheme.mutedInk)
            Spacer(minLength: 8)
            Text("Ranked by estimated earnings")
                .font(.flexBody(11, weight: .medium))
                .foregroundStyle(FlexbotTheme.faintInk)
        }
    }

    private func emptyState(title: String, message: String) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(FlexbotTheme.amber.opacity(0.12))
                    .frame(width: 74, height: 74)
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.amber)
            }

            Text(title)
                .font(.flexDisplay(25))
                .foregroundStyle(FlexbotTheme.ink)
                .multilineTextAlignment(.center)

            Text(message)
                .font(.flexBody(14))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 310)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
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

private struct WarehouseInsightCard: View {
    let rank: Int
    let insight: WarehouseInsight
    let recentBlocks: [ActivityRecord]
    let isExpanded: Bool
    let onToggle: () -> Void
    let onOpenBlock: (ActivityRecord) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    earningsRow
                    countsRow
                    activityChart
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Collapses recent blocks." : "Expands recent blocks from Activity history.")

            if isExpanded {
                expandedSection
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flexPanel(
            cornerRadius: 22,
            stroke: isExpanded ? FlexbotTheme.amber.opacity(0.32) : FlexbotTheme.hairline
        )
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(rank)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(FlexbotTheme.canvas)
                .frame(width: 24, height: 24)
                .background(FlexbotTheme.amber, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(insight.warehouseName)
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(FlexbotTheme.amber)
                .padding(.top, 5)
        }
    }

    private var earningsRow: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(FlexFormatters.money(insight.estimatedEarnings))
                    .font(.flexDisplay(25, weight: .bold))
                    .foregroundStyle(
                        insight.estimatedEarnings > 0 ? FlexbotTheme.mint : FlexbotTheme.ink
                    )
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("Estimated earnings")
                    .font(.flexBody(10, weight: .medium))
                    .foregroundStyle(FlexbotTheme.faintInk)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(
                    insight.averageHourlyRate > 0
                        ? "\(FlexFormatters.money(insight.averageHourlyRate))/hr"
                        : "—"
                )
                .font(.flexDisplay(20, weight: .bold))
                .foregroundStyle(FlexbotTheme.ink)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                Text("Avg hourly rate")
                    .font(.flexBody(10, weight: .medium))
                    .foregroundStyle(FlexbotTheme.faintInk)
            }
        }
    }

    private var countsRow: some View {
        HStack(spacing: 0) {
            WarehouseCountCell(value: insight.blocksSeen, label: "Blocks seen")
            countDivider
            WarehouseCountCell(value: insight.blocksAccepted, label: "Blocks accepted")
        }
        .padding(.vertical, 4)
    }

    private var countDivider: some View {
        Rectangle()
            .fill(FlexbotTheme.hairline)
            .frame(width: 1, height: 28)
            .padding(.horizontal, 6)
    }

    private var activityChart: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Activity by day")
                .font(.flexBody(10, weight: .semibold))
                .foregroundStyle(FlexbotTheme.mutedInk)
            WarehouseActivityBarChart(activity: insight.dailyActivity)
        }
    }

    private var expandedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
                .overlay(FlexbotTheme.hairline)

            Text("Recent blocks")
                .font(.flexBody(12, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)

            if recentBlocks.isEmpty {
                Text("No recent blocks in this period.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
            } else {
                VStack(spacing: 0) {
                    ForEach(recentBlocks) { record in
                        Button {
                            onOpenBlock(record)
                        } label: {
                            WarehouseRecentBlockRow(record: record)
                        }
                        .buttonStyle(.plain)

                        if record.id != recentBlocks.last?.id {
                            Divider()
                                .overlay(FlexbotTheme.hairline)
                        }
                    }
                }
            }
        }
    }
}

private struct WarehouseCountCell: View {
    let value: Int
    let label: String

    var body: some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.flexDisplay(20, weight: .bold))
                .foregroundStyle(FlexbotTheme.ink)
                .monospacedDigit()
            Text(label)
                .font(.flexBody(10, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

private struct WarehouseActivityBarChart: View {
    let activity: [WarehouseDayActivity]

    var body: some View {
        GeometryReader { geometry in
            let maxCount = max(activity.map(\.count).max() ?? 0, 1)
            let count = max(activity.count, 1)
            let spacing: CGFloat = count > 14 ? 2 : (count > 4 ? 4 : 6)
            let availableWidth = max(geometry.size.width - spacing * CGFloat(count - 1), 1)
            let rawBarWidth = availableWidth / CGFloat(count)
            let barWidth = count <= 2 ? min(42, rawBarWidth) : rawBarWidth

            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(activity) { point in
                    Capsule()
                        .fill(point.count > 0 ? FlexbotTheme.amber : FlexbotTheme.hairlineStrong)
                        .frame(
                            width: barWidth,
                            height: barHeight(for: point.count, maxCount: maxCount, maxHeight: geometry.size.height)
                        )
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private func barHeight(for count: Int, maxCount: Int, maxHeight: CGFloat) -> CGFloat {
        guard count > 0 else { return 3 }
        return max(4, maxHeight * CGFloat(count) / CGFloat(maxCount))
    }

    private var accessibilitySummary: String {
        let total = activity.reduce(0) { $0 + $1.count }
        let activeDays = activity.filter { $0.count > 0 }.count
        return "Activity by day: \(total) blocks across \(activeDays) days."
    }
}

private struct WarehouseRecentBlockRow: View {
    let record: ActivityRecord

    private var tint: Color {
        switch record.outcome {
        case .accepted: FlexbotTheme.mint
        case .matched: FlexbotTheme.amber
        case .skipped: FlexbotTheme.mutedInk
        case .failed: FlexbotTheme.coral
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: record.outcome.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(record.offer.payText)
                        .font(.flexBody(14, weight: .bold))
                        .foregroundStyle(FlexbotTheme.ink)
                        .monospacedDigit()
                    Text(FlexFormatters.duration(minutes: record.offer.durationMinutes))
                        .font(.flexBody(11, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                    Spacer(minLength: 6)
                    Text(record.timestamp.formatted(date: .abbreviated, time: .shortened))
                        .font(.flexBody(10))
                        .foregroundStyle(FlexbotTheme.faintInk)
                }

                Text("\(record.outcome.activityLabel) · \(record.reason)")
                    .font(.flexBody(11))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .lineLimit(1)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(FlexbotTheme.faintInk)
                .padding(.top, 4)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(record.offer.payText) block, \(record.outcome.activityLabel): \(record.reason)."
        )
        .accessibilityHint("Opens block details")
    }
}

#Preview {
    NavigationStack {
        WarehouseInsightsView()
            .environment(FlexbotModel.preview())
    }
}
