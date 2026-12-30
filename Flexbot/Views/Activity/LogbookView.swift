//
//  LogbookView.swift
//  Flexbot
//

import SwiftUI

struct LogbookView: View {
    @Environment(FlexbotModel.self) private var model

    @State private var selectedWeekStart = WeekCalendar.mondayStart(of: Date())
    @State private var editingBlock: LogbookBlock?

    private var calendar: Calendar {
        Calendar.current
    }

    private var allBlocks: [LogbookBlock] {
        LogbookCalculator.acceptedBlocks(
            activityRecords: model.activityRecords,
            acceptedBlocks: model.acceptedBlocks
        )
    }

    private var weekBlocks: [LogbookBlock] {
        LogbookCalculator.blocks(
            inWeekContaining: selectedWeekStart,
            from: allBlocks,
            calendar: calendar
        )
    }

    private var summary: LogbookWeekSummary {
        LogbookCalculator.summary(
            for: weekBlocks,
            entries: model.blockLogEntries
        )
    }

    private var isCurrentWeek: Bool {
        calendar.isDate(
            selectedWeekStart,
            inSameDayAs: WeekCalendar.mondayStart(of: Date(), calendar: calendar)
        )
    }

    var body: some View {
        ZStack {
            FlexbotBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Log mileage and expenses for accepted blocks, grouped by week.")
                        .font(.flexBody(14))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)

                    weekNavigator

                    if allBlocks.isEmpty {
                        emptyState(
                            title: "No logbook entries yet",
                            message: "Accepted blocks will appear here grouped by week. Open any accepted block's details and add mileage and expenses to start your logbook."
                        )
                    } else {
                        summaryCard

                        if weekBlocks.isEmpty {
                            emptyState(
                                title: "No accepted blocks this week",
                                message: "Use the arrows to check another week, or open any accepted block's details to log mileage and expenses."
                            )
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("Week of \(weekRangeTitle)")
                                        .font(.flexBody(12, weight: .bold))
                                        .foregroundStyle(FlexbotTheme.faintInk)
                                    Spacer(minLength: 8)
                                    Text("\(weekBlocks.count) \(weekBlocks.count == 1 ? "block" : "blocks")")
                                        .font(.flexBody(11, weight: .semibold))
                                        .foregroundStyle(FlexbotTheme.faintInk)
                                }

                                LazyVStack(spacing: 12) {
                                    ForEach(weekBlocks) { block in
                                        LogbookBlockCard(
                                            block: block,
                                            entry: model.blockLogEntry(for: block.id)
                                        ) {
                                            editingBlock = block
                                        }
                                    }
                                }
                                .animation(.snappy(duration: 0.25), value: selectedWeekStart)
                                .animation(.snappy(duration: 0.25), value: model.blockLogEntries)
                            }
                        }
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
        .navigationTitle("Logbook")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("This week") {
                    selectWeek(WeekCalendar.mondayStart(of: Date(), calendar: calendar))
                }
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.amber)
                .disabled(isCurrentWeek)
                .accessibilityHint("Jumps to the current week.")
            }
        }
        .sheet(item: $editingBlock) { block in
            BlockLogEditorView(offer: block.offer)
        }
    }

    private var weekNavigator: some View {
        HStack(spacing: 12) {
            Button {
                shiftWeek(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 38, height: 38)
                    .foregroundStyle(FlexbotTheme.ink)
                    .background(FlexbotTheme.surfaceRaised, in: Circle())
                    .overlay {
                        Circle().strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Previous week")

            Spacer(minLength: 8)

            VStack(spacing: 2) {
                Text(weekRangeTitle)
                    .font(.flexDisplay(20, weight: .bold))
                    .foregroundStyle(FlexbotTheme.ink)
                    .monospacedDigit()
                Text(isCurrentWeek ? "This week" : "Selected week")
                    .font(.flexBody(12, weight: .semibold))
                    .foregroundStyle(isCurrentWeek ? FlexbotTheme.amber : FlexbotTheme.mutedInk)
            }

            Spacer(minLength: 8)

            Button {
                shiftWeek(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 38, height: 38)
                    .foregroundStyle(FlexbotTheme.ink)
                    .background(FlexbotTheme.surfaceRaised, in: Circle())
                    .overlay {
                        Circle().strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Next week")
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Week summary")
                    .font(.flexTitle(15, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Spacer(minLength: 8)
                Text(weekRangeTitle)
                    .font(.flexBody(11, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
            }

            HStack(spacing: 0) {
                LogbookSummaryCell(
                    value: FlexFormatters.miles(summary.miles),
                    label: "Miles driven",
                    tint: FlexbotTheme.ink
                )
                summaryDivider
                LogbookSummaryCell(
                    value: FlexFormatters.money(summary.expenses),
                    label: "Expenses",
                    tint: FlexbotTheme.ink
                )
                summaryDivider
                LogbookSummaryCell(
                    value: FlexFormatters.money(summary.netEarnings),
                    label: "Net earnings",
                    tint: summary.netEarnings >= 0 ? FlexbotTheme.mint : FlexbotTheme.coral
                )
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flexPanel(cornerRadius: 22)
    }

    private var summaryDivider: some View {
        Rectangle()
            .fill(FlexbotTheme.hairline)
            .frame(width: 1, height: 34)
            .padding(.horizontal, 5)
    }

    private var weekRangeTitle: String {
        let start = WeekCalendar.mondayStart(of: selectedWeekStart, calendar: calendar)
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let startText = start.formatted(.dateTime.month(.abbreviated).day())
        let endText = end.formatted(.dateTime.month(.abbreviated).day())
        return "\(startText) – \(endText)"
    }

    private func emptyState(title: String, message: String) -> some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(FlexbotTheme.amber.opacity(0.12))
                    .frame(width: 74, height: 74)
                Image(systemName: "book.closed")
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
                .frame(maxWidth: 320)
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

    private func selectWeek(_ weekStart: Date) {
        let target = WeekCalendar.mondayStart(of: weekStart, calendar: calendar)
        guard !calendar.isDate(target, inSameDayAs: selectedWeekStart) else { return }
        withAnimation(.snappy(duration: 0.25)) {
            selectedWeekStart = target
        }
    }

    private func shiftWeek(_ delta: Int) {
        guard let target = calendar.date(byAdding: .day, value: delta * 7, to: selectedWeekStart) else {
            return
        }
        selectWeek(target)
    }
}

private struct LogbookSummaryCell: View {
    let value: String
    let label: String
    let tint: Color

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.flexDisplay(19, weight: .bold))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(label)
                .font(.flexBody(10, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

private struct LogbookBlockCard: View {
    let block: LogbookBlock
    let entry: BlockLogEntry?
    let onEdit: () -> Void

    private var netEarnings: Double {
        LogbookCalculator.netEarnings(for: block.offer, entry: entry)
    }

    var body: some View {
        Button(action: onEdit) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(block.offer.payText)
                        .font(.flexDisplay(24, weight: .bold))
                        .foregroundStyle(FlexbotTheme.ink)
                        .monospacedDigit()
                    Text(FlexFormatters.duration(minutes: block.offer.durationMinutes))
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                    Spacer(minLength: 6)
                    StatusPill(
                        text: "Accepted",
                        systemImage: "checkmark.seal.fill",
                        tint: FlexbotTheme.mint
                    )
                }

                Text(block.offer.warehouseName)
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                    .lineLimit(1)

                Text(block.offer.fullDateText)
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .lineLimit(1)

                Divider()
                    .overlay(FlexbotTheme.hairline)

                HStack(spacing: 0) {
                    LogbookCardMetric(
                        value: FlexFormatters.miles(entry?.miles ?? 0),
                        label: "Miles",
                        tint: FlexbotTheme.ink
                    )
                    cardDivider
                    LogbookCardMetric(
                        value: FlexFormatters.money(entry?.expenses ?? 0),
                        label: "Expenses",
                        tint: FlexbotTheme.ink
                    )
                    cardDivider
                    LogbookCardMetric(
                        value: FlexFormatters.money(netEarnings),
                        label: "Net earnings",
                        tint: netEarnings >= 0 ? FlexbotTheme.mint : FlexbotTheme.coral
                    )
                }

                HStack(spacing: 6) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 11, weight: .semibold))
                    Text(entry == nil ? "Tap to log mileage and expenses" : "Tap to edit mileage and expenses")
                        .font(.flexBody(11, weight: .semibold))
                }
                .foregroundStyle(entry == nil ? FlexbotTheme.amber : FlexbotTheme.faintInk)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .flexPanel(
                cornerRadius: 22,
                stroke: entry == nil ? FlexbotTheme.hairline : FlexbotTheme.mint.opacity(0.22)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(block.offer.payText) block, \(FlexFormatters.duration(minutes: block.offer.durationMinutes)), \(block.offer.warehouseName). \(FlexFormatters.miles(entry?.miles ?? 0)) driven, \(FlexFormatters.money(entry?.expenses ?? 0)) expenses, \(FlexFormatters.money(netEarnings)) net earnings."
        )
        .accessibilityHint(entry == nil ? "Opens the mileage and expense editor." : "Edits the logged mileage and expenses.")
    }

    private var cardDivider: some View {
        Rectangle()
            .fill(FlexbotTheme.hairline)
            .frame(width: 1, height: 30)
            .padding(.horizontal, 5)
    }
}

private struct LogbookCardMetric: View {
    let value: String
    let label: String
    let tint: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.flexBody(15, weight: .bold))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(label)
                .font(.flexBody(10, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(value)")
    }
}

#Preview {
    NavigationStack {
        LogbookView()
            .environment(FlexbotModel.preview())
    }
}
