//
//  ActivityView.swift
//  Flexbot
//

import SwiftUI

struct ActivityView: View {
    @Environment(FlexbotModel.self) private var model

    @State private var dateFilter: ActivityDateFilter = .all
    @State private var outcomeFilter: OfferOutcome?
    @State private var showDatePicker = false
    @State private var pickedDate = Date()
    @State private var showClearConfirmation = false
    @State private var selectedRecord: ActivityRecord?
    @State private var isExporting = false
    @State private var shareFile: ShareFile?
    @State private var exportNoticeTitle = ""
    @State private var exportNoticeMessage = ""
    @State private var showExportNotice = false
    @State private var showGoalEditor = false
    @State private var showCalendar = false
    @State private var showWarehouseInsights = false
    @State private var showLogbook = false

    private var filteredRecords: [ActivityRecord] {
        model.filteredActivityRecords(date: dateFilter, outcome: outcomeFilter)
    }

    private var groupedRecords: [ActivityDayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: filteredRecords) { record in
            calendar.startOfDay(for: record.timestamp)
        }
        return grouped.keys
            .sorted(by: >)
            .map { day in ActivityDayGroup(day: day, records: grouped[day] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        summarySection
                        filterBar
                        timelineSection
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, FlexbotTheme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
                .refreshable {
                    await model.refreshActivityFromWorker()
                }
            }
            .navigationTitle("Activity")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button {
                        showCalendar = true
                    } label: {
                        Image(systemName: "calendar")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(FlexbotTheme.amber)
                    }
                    .accessibilityLabel("Open weekly block calendar")
                    .accessibilityHint("Opens the calendar of accepted blocks and scanning windows.")

                    Button {
                        showWarehouseInsights = true
                    } label: {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(FlexbotTheme.amber)
                    }
                    .accessibilityLabel("Open warehouse insights")
                    .accessibilityHint("Compares warehouse performance from your Activity history.")

                    Button {
                        showLogbook = true
                    } label: {
                        Image(systemName: "book.closed")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(FlexbotTheme.amber)
                    }
                    .accessibilityLabel("Open logbook")
                    .accessibilityHint("Logs mileage and expenses for accepted blocks.")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        exportFilteredRecords()
                    } label: {
                        HStack(spacing: 5) {
                            if isExporting {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(isExporting ? "Exporting" : "Export")
                        }
                    }
                    .font(.flexBody(14, weight: .semibold))
                    .disabled(isExporting)
                    .accessibilityLabel("Export activity as CSV")
                    .accessibilityHint("Creates a CSV of the currently shown blocks and opens the share sheet.")

                    Button("Clear") {
                        showClearConfirmation = true
                    }
                    .font(.flexBody(14, weight: .semibold))
                    .foregroundStyle(
                        model.hasAnyActivityHistory ? FlexbotTheme.coral : FlexbotTheme.faintInk
                    )
                    .disabled(!model.hasAnyActivityHistory)
                    .accessibilityHint("Opens a confirmation to clear activity history.")
                }
            }
            .sheet(item: $selectedRecord) { record in
                ActivityDetailView(record: record)
            }
            .sheet(isPresented: $showDatePicker) {
                datePickerSheet
            }
            .sheet(item: $shareFile, onDismiss: cleanupShareFile) { file in
                ShareSheet(items: [file.url])
            }
            .sheet(isPresented: $showGoalEditor) {
                WeeklyGoalEditorView()
            }
            .alert(exportNoticeTitle, isPresented: $showExportNotice) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(exportNoticeMessage)
            }
            .confirmationDialog(
                "Clear history?",
                isPresented: $showClearConfirmation,
                titleVisibility: .visible
            ) {
                Button("Clear history", role: .destructive) {
                    Task { await model.clearActivityHistory() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes every block record and resets the today and week summary on this phone and on the paired cloud worker.")
            }
            .task {
                await model.refreshActivityFromWorker()
            }
            .navigationDestination(isPresented: $showCalendar) {
                WeeklyCalendarView()
            }
            .navigationDestination(isPresented: $showWarehouseInsights) {
                WarehouseInsightsView()
            }
            .navigationDestination(isPresented: $showLogbook) {
                LogbookView()
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Activity")
                .font(.flexDisplay(32))
                .foregroundStyle(FlexbotTheme.ink)

            Text("Every block Flexbot saw, what happened to it, and why.")
                .font(.flexBody(14))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summarySection: some View {
        HStack(alignment: .top, spacing: 12) {
            ActivitySummaryCard(title: "Today", summary: model.todayActivitySummary)
            WeeklySummaryCard(
                summary: model.weekActivitySummary,
                goalProgress: model.weeklyEarningsGoalProgress,
                onSetGoal: { showGoalEditor = true },
                onEditGoal: { showGoalEditor = true },
                onClearGoal: { model.clearWeeklyEarningsGoal() }
            )
        }
    }

    private var filterBar: some View {
        HStack(spacing: 10) {
            Menu {
                Button {
                    dateFilter = .all
                } label: {
                    filterMenuLabel("All dates", selected: dateFilter == .all)
                }
                Button {
                    dateFilter = .today
                } label: {
                    filterMenuLabel("Today", selected: dateFilter == .today)
                }
                Button {
                    dateFilter = .yesterday
                } label: {
                    filterMenuLabel("Yesterday", selected: dateFilter == .yesterday)
                }
                Button {
                    dateFilter = .last7Days
                } label: {
                    filterMenuLabel("Last 7 days", selected: dateFilter == .last7Days)
                }
                Button {
                    dateFilter = .last30Days
                } label: {
                    filterMenuLabel("Last 30 days", selected: dateFilter == .last30Days)
                }
                Divider()
                Button {
                    if case .specific(let date) = dateFilter {
                        pickedDate = date
                    } else {
                        pickedDate = Date()
                    }
                    showDatePicker = true
                } label: {
                    Label("Choose a date…", systemImage: "calendar")
                }
            } label: {
                FilterBarLabel(systemImage: "calendar", title: dateFilter.title)
            }

            Menu {
                Button {
                    outcomeFilter = nil
                } label: {
                    filterMenuLabel("All outcomes", selected: outcomeFilter == nil)
                }
                ForEach(OfferOutcome.allCases, id: \.self) { outcome in
                    Button {
                        outcomeFilter = outcome
                    } label: {
                        filterMenuLabel(outcome.activityLabel, selected: outcomeFilter == outcome)
                    }
                }
            } label: {
                FilterBarLabel(
                    systemImage: "line.3.horizontal.decrease.circle",
                    title: outcomeFilter?.activityLabel ?? "All outcomes"
                )
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var timelineSection: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Timeline")
                .font(.flexDisplay(24))
                .foregroundStyle(FlexbotTheme.ink)
            Spacer(minLength: 8)
            if !filteredRecords.isEmpty {
                Text("\(filteredRecords.count) \(filteredRecords.count == 1 ? "block" : "blocks")")
                    .font(.flexBody(12, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
            }
        }

        if filteredRecords.isEmpty {
            emptyState
        } else {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(groupedRecords) { group in
                    VStack(alignment: .leading, spacing: 10) {
                        dayHeader(for: group.day, count: group.records.count)
                        ForEach(group.records) { record in
                            ActivityTimelineRow(record: record) {
                                selectedRecord = record
                            }
                        }
                    }
                }
            }
            .animation(.snappy(duration: 0.25), value: filteredRecords)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(FlexbotTheme.amber.opacity(0.12))
                    .frame(width: 54, height: 54)
                Image(systemName: "list.bullet.clipboard")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.amber)
            }

            Text(model.activityRecords.isEmpty ? "No blocks recorded yet" : "No blocks in this view")
                .font(.flexTitle(17, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)

            Text(
                model.activityRecords.isEmpty
                    ? "Blocks Flexbot sees, accepts or skips will appear here with the reason and pay."
                    : "Try another date or outcome filter to see more of your history."
            )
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

    private func dayHeader(for day: Date, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(dayTitle(for: day))
                .font(.flexBody(12, weight: .bold))
                .foregroundStyle(FlexbotTheme.faintInk)
            Spacer(minLength: 8)
            Text("\(count)")
                .font(.flexBody(11, weight: .semibold))
                .foregroundStyle(FlexbotTheme.faintInk)
                .monospacedDigit()
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(dayTitle(for: day)), \(count) blocks")
    }

    private func dayTitle(for day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "TODAY" }
        if calendar.isDateInYesterday(day) { return "YESTERDAY" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()).uppercased()
    }

    private func filterMenuLabel(_ title: String, selected: Bool) -> some View {
        Label(title, systemImage: selected ? "checkmark" : "circle")
    }

    private func exportFilteredRecords() {
        guard !isExporting else { return }
        let records = filteredRecords
        guard !records.isEmpty else {
            exportNoticeTitle = "Nothing to export"
            exportNoticeMessage = model.activityRecords.isEmpty
                ? "No blocks have been recorded yet. Once Flexbot sees blocks, you can export them here."
                : "No blocks match the current date and outcome filters. Try another filter, then export again."
            showExportNotice = true
            return
        }

        isExporting = true
        Task { @MainActor in
            await Task.yield()
            do {
                let url = try ActivityCSVExporter.write(records: records)
                isExporting = false
                shareFile = ShareFile(url: url)
            } catch {
                isExporting = false
                exportNoticeTitle = "Export failed"
                exportNoticeMessage = "Couldn't prepare the CSV file. \(error.localizedDescription)"
                showExportNotice = true
            }
        }
    }

    private func cleanupShareFile() {
        if let url = shareFile?.url {
            try? FileManager.default.removeItem(at: url)
        }
        shareFile = nil
    }

    private var datePickerSheet: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                VStack(spacing: 16) {
                    DatePicker(
                        "Choose a date",
                        selection: $pickedDate,
                        displayedComponents: .date
                    )
                    .datePickerStyle(.graphical)
                    .tint(FlexbotTheme.amber)
                    .padding(12)
                    .background(
                        FlexbotTheme.surface,
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
                    }
                }
                .padding(.horizontal, FlexbotTheme.pagePadding)
                .frame(maxWidth: 520)
            }
            .navigationTitle("Choose a date")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        showDatePicker = false
                    }
                    .font(.flexBody(15, weight: .semibold))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Apply") {
                        dateFilter = .specific(pickedDate)
                        showDatePicker = false
                    }
                    .font(.flexBody(15, weight: .bold))
                    .foregroundStyle(FlexbotTheme.amber)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct ShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ActivityDayGroup: Identifiable {
    let day: Date
    let records: [ActivityRecord]

    var id: Date { day }
}

private struct WeeklySummaryCard: View {
    let summary: ActivitySummary
    let goalProgress: WeeklyEarningsGoalProgress?
    let onSetGoal: () -> Void
    let onEditGoal: () -> Void
    let onClearGoal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                Text("This week")
                    .font(.flexBody(12, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)

                VStack(alignment: .leading, spacing: 2) {
                    Text(FlexFormatters.money(summary.earnings))
                        .font(.flexDisplay(26, weight: .bold))
                        .foregroundStyle(FlexbotTheme.ink)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                    Text("Estimated earnings")
                        .font(.flexBody(10, weight: .medium))
                        .foregroundStyle(FlexbotTheme.faintInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Divider()
                    .overlay(FlexbotTheme.hairline)

                VStack(spacing: 6) {
                    SummaryRow(label: "Scans", value: "\(summary.scans)")
                    SummaryRow(label: "Matches", value: "\(summary.matches)")
                    SummaryRow(label: "Accepted", value: "\(summary.secured)")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(
                "This week: \(summary.scans) scans, \(summary.matches) matches, \(summary.secured) accepted, \(FlexFormatters.money(summary.earnings)) estimated earnings."
            )

            Divider()
                .overlay(FlexbotTheme.hairline)

            if let progress = goalProgress {
                goalSection(progress)
            } else {
                Button(action: onSetGoal) {
                    Label("Set weekly goal", systemImage: "target")
                        .font(.flexBody(11, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 2)
                .accessibilityHint("Opens the weekly earnings goal editor.")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flexPanel(
            cornerRadius: 22,
            stroke: goalProgress?.isMet == true
                ? FlexbotTheme.mint.opacity(0.4)
                : FlexbotTheme.hairline
        )
    }

    @ViewBuilder
    private func goalSection(_ progress: WeeklyEarningsGoalProgress) -> some View {
        let tint = progress.isMet ? FlexbotTheme.mint : FlexbotTheme.amber

        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("Goal \(FlexFormatters.money(progress.goal))")
                    .font(.flexBody(10, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text("\(progress.percentageReached)%")
                    .font(.flexBody(12, weight: .bold))
                    .foregroundStyle(tint)
                    .monospacedDigit()
            }

            GoalProgressBar(fraction: progress.fraction, tint: tint)

            Text(
                progress.isMet
                    ? "Goal met · \(FlexFormatters.money(progress.remaining)) to go"
                    : "\(FlexFormatters.money(progress.remaining)) to go"
            )
            .font(.flexBody(10, weight: .semibold))
            .foregroundStyle(progress.isMet ? FlexbotTheme.mint : FlexbotTheme.mutedInk)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityLabel(
                progress.isMet
                    ? "Goal met. \(progress.percentageReached) percent reached. \(FlexFormatters.money(progress.remaining)) still needed."
                    : "\(progress.percentageReached) percent reached. \(FlexFormatters.money(progress.remaining)) still needed."
            )

            HStack(spacing: 12) {
                Button(action: onEditGoal) {
                    Text("Edit")
                        .font(.flexBody(11, weight: .bold))
                        .foregroundStyle(FlexbotTheme.amber)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edits the weekly earnings goal.")

                Button(action: onClearGoal) {
                    Text("Clear")
                        .font(.flexBody(11, weight: .bold))
                        .foregroundStyle(FlexbotTheme.coral)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Clears the weekly earnings goal from the Activity summary.")
            }
        }
    }
}

private struct GoalProgressBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(FlexbotTheme.hairlineStrong)
                Capsule()
                    .fill(tint)
                    .frame(width: max(0, proxy.size.width * CGFloat(min(max(fraction, 0), 1))))
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

private struct ActivitySummaryCard: View {
    let title: String
    let summary: ActivitySummary

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.flexBody(12, weight: .semibold))
                .foregroundStyle(FlexbotTheme.mutedInk)

            VStack(alignment: .leading, spacing: 2) {
                Text(FlexFormatters.money(summary.earnings))
                    .font(.flexDisplay(26, weight: .bold))
                    .foregroundStyle(FlexbotTheme.ink)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                Text("Estimated earnings")
                    .font(.flexBody(10, weight: .medium))
                    .foregroundStyle(FlexbotTheme.faintInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Divider()
                .overlay(FlexbotTheme.hairline)

            VStack(spacing: 6) {
                SummaryRow(label: "Scans", value: "\(summary.scans)")
                SummaryRow(label: "Matches", value: "\(summary.matches)")
                SummaryRow(label: "Accepted", value: "\(summary.secured)")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flexPanel(cornerRadius: 22)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(title): \(summary.scans) scans, \(summary.matches) matches, \(summary.secured) accepted, \(FlexFormatters.money(summary.earnings)) estimated earnings."
        )
    }
}

private struct SummaryRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.flexBody(11, weight: .medium))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            Text(value)
                .font(.flexBody(13, weight: .bold))
                .foregroundStyle(FlexbotTheme.ink)
                .monospacedDigit()
        }
    }
}

private struct FilterBarLabel: View {
    let systemImage: String
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FlexbotTheme.amber)
            Text(title)
                .font(.flexBody(13, weight: .semibold))
                .foregroundStyle(FlexbotTheme.ink)
                .lineLimit(1)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(FlexbotTheme.mutedInk)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(FlexbotTheme.surfaceRaised, in: Capsule())
        .overlay {
            Capsule().strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
        }
    }
}

private struct ActivityTimelineRow: View {
    let record: ActivityRecord
    let onOpen: () -> Void

    private var tint: Color {
        switch record.outcome {
        case .accepted: FlexbotTheme.mint
        case .matched: FlexbotTheme.amber
        case .skipped: FlexbotTheme.mutedInk
        case .failed: FlexbotTheme.coral
        }
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.16))
                        .frame(width: 36, height: 36)
                    Image(systemName: record.outcome.systemImage)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .overlay {
                    Circle()
                        .strokeBorder(tint.opacity(0.26), lineWidth: 1)
                }
                .padding(.top, 1)

                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(record.offer.payText)
                            .font(.flexDisplay(22, weight: .bold))
                            .foregroundStyle(FlexbotTheme.ink)
                            .monospacedDigit()
                        Text(FlexFormatters.duration(minutes: record.offer.durationMinutes))
                            .font(.flexBody(12, weight: .semibold))
                            .foregroundStyle(FlexbotTheme.mutedInk)
                        Spacer(minLength: 6)
                        StatusPill(
                            text: record.outcome.activityLabel,
                            systemImage: record.outcome.systemImage,
                            tint: tint
                        )
                    }

                    Text(record.offer.warehouseName)
                        .font(.flexBody(13, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink.opacity(0.92))
                        .lineLimit(1)

                    Text(record.offer.fullDateText)
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .lineLimit(1)

                    HStack(alignment: .top, spacing: 6) {
                        Text(record.reason)
                            .font(.flexBody(12))
                            .foregroundStyle(FlexbotTheme.faintInk)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(record.timestamp.formatted(date: .omitted, time: .shortened))
                            .font(.flexBody(11, weight: .medium))
                            .foregroundStyle(FlexbotTheme.faintInk)
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(FlexbotTheme.faintInk)
                    .padding(.top, 6)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .flexPanel(cornerRadius: 20, stroke: tint.opacity(0.16))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(record.offer.payText) block, \(FlexFormatters.duration(minutes: record.offer.durationMinutes)), \(record.offer.warehouseName). \(record.outcome.activityLabel): \(record.reason)."
        )
        .accessibilityHint("Opens block details")
    }
}

#Preview {
    ActivityView()
        .environment(FlexbotModel.preview())
}
