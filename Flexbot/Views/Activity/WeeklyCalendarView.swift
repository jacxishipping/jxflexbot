//
//  WeeklyCalendarView.swift
//  Flexbot
//

import SwiftUI

struct WeeklyCalendarView: View {
    @Environment(FlexbotModel.self) private var model

    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var selectedRecord: ActivityRecord?

    private let hourHeight: CGFloat = 52
    private let timeColumnWidth: CGFloat = 48
    private let weekStripHeight: CGFloat = 60

    private static let hourFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h a"
        return formatter
    }()

    private var calendar: Calendar {
        Calendar.current
    }

    private var weekDays: [Date] {
        WeekCalendar.weekDays(containing: selectedDay, calendar: calendar)
    }

    private var weekStart: Date {
        WeekCalendar.mondayStart(of: selectedDay, calendar: calendar)
    }

    private var isCurrentWeek: Bool {
        calendar.isDate(selectedDay, equalTo: Date(), toGranularity: .weekOfYear)
    }

    private var dayStart: Date {
        calendar.startOfDay(for: selectedDay)
    }

    private var dayEnd: Date {
        calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
    }

    private var totalGridHeight: CGFloat {
        hourHeight * 24
    }

    private var acceptedRecords: [ActivityRecord] {
        var seen = Set<String>()
        var result: [ActivityRecord] = []

        for record in model.activityRecords where record.outcome == .accepted {
            if seen.insert(record.offer.offerId).inserted {
                result.append(record)
            }
        }
        for block in model.acceptedBlocks {
            if seen.insert(block.offer.offerId).inserted {
                result.append(
                    ActivityRecord(
                        id: ActivityRecord.deviceID(offerId: block.offer.offerId),
                        offer: block.offer,
                        outcome: .accepted,
                        reason: "Accepted automatically",
                        timestamp: block.acceptedAt
                    )
                )
            }
        }
        return result
    }

    private var selectedDayBlocks: [ActivityRecord] {
        WeekCalendar.blocks(on: selectedDay, from: acceptedRecords, calendar: calendar)
    }

    private var selectedDayEarnings: Double {
        selectedDayBlocks.reduce(0) { $0 + $1.offer.pay }
    }

    var body: some View {
        ZStack {
            FlexbotBackground()

            VStack(spacing: 0) {
                weekHeader
                    .padding(.horizontal, FlexbotTheme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 12)

                weekStrip
                    .padding(.horizontal, FlexbotTheme.pagePadding)
                    .padding(.bottom, 12)

                Divider()
                    .overlay(FlexbotTheme.hairline)

                dayGrid
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle("Block calendar")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Today") {
                    selectDay(calendar.startOfDay(for: Date()))
                }
                .font(.flexBody(14, weight: .semibold))
                .foregroundStyle(FlexbotTheme.amber)
                .disabled(calendar.isDateInToday(selectedDay))
                .accessibilityHint("Jumps to today.")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            daySummaryBar
        }
        .sheet(item: $selectedRecord) { record in
            ActivityDetailView(record: record)
        }
    }

    private var weekHeader: some View {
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
                Text(selectedDayTitle)
                    .font(.flexBody(12, weight: .semibold))
                    .foregroundStyle(
                        calendar.isDateInToday(selectedDay) ? FlexbotTheme.amber : FlexbotTheme.mutedInk
                    )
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

    private var weekStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text("Week overview")
                    .font(.flexBody(13, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    Circle().fill(FlexbotTheme.amber).frame(width: 6, height: 6)
                    Text("Scanning")
                        .font(.flexBody(10, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                }
                HStack(spacing: 5) {
                    Circle().fill(FlexbotTheme.mutedInk.opacity(0.65)).frame(width: 6, height: 6)
                    Text("Quiet")
                        .font(.flexBody(10, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                }
            }

            HStack(spacing: 6) {
                ForEach(weekDays, id: \.self) { day in
                    weekDayColumn(day)
                }
            }

            if !model.schedule.isEnabled {
                Text("Schedule is off · Flexbot scans all day when running")
                    .font(.flexBody(10, weight: .medium))
                    .foregroundStyle(FlexbotTheme.faintInk)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flexPanel(cornerRadius: 20)
    }

    private func weekDayColumn(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDay)
        let isToday = calendar.isDateInToday(day)
        let profile = model.schedule.profile(for: day, calendar: calendar)
        let scheduleEnabled = model.schedule.isEnabled
        let scanSegments = scheduleEnabled
            ? (profile.isEnabled ? profile.scanningTimelineSegments : [])
            : [CalendarTimelineSegment(startFraction: 0, lengthFraction: 1)]
        let quietSegments = scheduleEnabled && profile.isEnabled ? profile.quietTimelineSegments : []

        return Button {
            selectDay(day)
        } label: {
            VStack(spacing: 5) {
                Text(weekdayInitial(day))
                    .font(.flexBody(10, weight: .bold))
                    .foregroundStyle(isSelected ? FlexbotTheme.amber : FlexbotTheme.faintInk)

                Text(dayNumber(day))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(isSelected ? FlexbotTheme.canvas : FlexbotTheme.ink)
                    .frame(width: 24, height: 24)
                    .background(
                        isSelected ? FlexbotTheme.amber : Color.clear,
                        in: Circle()
                    )
                    .overlay(alignment: .bottom) {
                        if isToday && !isSelected {
                            Circle()
                                .fill(FlexbotTheme.amber)
                                .frame(width: 4, height: 4)
                                .offset(y: 5)
                        }
                    }

                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(FlexbotTheme.surface)

                        ForEach(Array(scanSegments.enumerated()), id: \.offset) { _, segment in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(
                                    FlexbotTheme.amber.opacity(scheduleEnabled ? 0.9 : 0.4)
                                )
                                .frame(
                                    height: max(2, geometry.size.height * CGFloat(segment.lengthFraction))
                                )
                                .offset(y: geometry.size.height * CGFloat(segment.startFraction))
                        }

                        ForEach(Array(quietSegments.enumerated()), id: \.offset) { _, segment in
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(FlexbotTheme.mutedInk.opacity(0.55))
                                .frame(
                                    height: max(2, geometry.size.height * CGFloat(segment.lengthFraction))
                                )
                                .offset(y: geometry.size.height * CGFloat(segment.startFraction))
                        }
                    }
                }
                .frame(height: weekStripHeight)
                .overlay {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(
                            isSelected ? FlexbotTheme.amber.opacity(0.55) : FlexbotTheme.hairline,
                            lineWidth: 1
                        )
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .background(
                FlexbotTheme.amber.opacity(isSelected ? 0.09 : 0),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(selectedDayTitle(for: day)) schedule")
        .accessibilityHint("Selects this day in the calendar.")
    }

    private var dayGrid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        ForEach(0..<24, id: \.self) { hour in
                            hourRow(hour)
                                .frame(height: hourHeight, alignment: .top)
                                .id(hour)
                        }
                    }

                    GeometryReader { geometry in
                        ZStack(alignment: .topLeading) {
                            ForEach(selectedDayBlocks) { record in
                                blockCard(record)
                                    .frame(
                                        width: max(geometry.size.width - timeColumnWidth - 10, 120),
                                        alignment: .leading
                                    )
                                    .offset(
                                        x: timeColumnWidth + 8,
                                        y: blockOffsetTop(record)
                                    )
                            }
                        }
                    }
                    .frame(height: totalGridHeight)
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                DispatchQueue.main.async {
                    proxy.scrollTo(targetHour(for: selectedDay), anchor: .top)
                }
            }
            .onChange(of: selectedDay) { _, newDay in
                withAnimation(.snappy(duration: 0.28)) {
                    proxy.scrollTo(targetHour(for: newDay), anchor: .top)
                }
            }
            .animation(.snappy(duration: 0.25), value: selectedDay)
        }
    }

    private func hourRow(_ hour: Int) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(hourLabel(hour))
                .font(.flexBody(10, weight: .medium))
                .foregroundStyle(FlexbotTheme.faintInk)
                .monospacedDigit()
                .frame(width: timeColumnWidth, alignment: .leading)
                .offset(y: -5)

            Rectangle()
                .fill(FlexbotTheme.hairline)
                .frame(height: 1)
                .frame(maxWidth: .infinity)
        }
    }

    private func blockCard(_ record: ActivityRecord) -> some View {
        Button {
            selectedRecord = record
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(record.offer.payText)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                    Text(FlexFormatters.duration(minutes: record.offer.durationMinutes))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                }
                Text(record.offer.warehouseName)
                    .font(.flexBody(10, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(FlexbotTheme.canvas)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: blockCardHeight(record), alignment: .topLeading)
            .background(
                FlexbotTheme.mint,
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(FlexbotTheme.canvas.opacity(0.14), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(record.offer.payText) block, \(FlexFormatters.duration(minutes: record.offer.durationMinutes)), \(record.offer.warehouseName), starts \(record.offer.startTime.formatted(date: .omitted, time: .shortened))."
        )
        .accessibilityHint("Opens block details")
    }

    private var daySummaryBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Blocks accepted")
                    .font(.flexBody(11, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                Text("\(selectedDayBlocks.count)")
                    .font(.flexDisplay(25, weight: .bold))
                    .foregroundStyle(
                        selectedDayBlocks.isEmpty ? FlexbotTheme.ink : FlexbotTheme.mint
                    )
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text("Estimated earnings")
                    .font(.flexBody(11, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                Text(FlexFormatters.money(selectedDayEarnings))
                    .font(.flexDisplay(25, weight: .bold))
                    .foregroundStyle(
                        selectedDayEarnings > 0 ? FlexbotTheme.mint : FlexbotTheme.ink
                    )
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, FlexbotTheme.pagePadding)
        .padding(.vertical, 12)
        .background(FlexbotTheme.surface)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(FlexbotTheme.hairline)
                .frame(height: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(selectedDayBlocks.count) blocks accepted, \(FlexFormatters.money(selectedDayEarnings)) estimated earnings for \(selectedDayTitle)."
        )
    }

    private var weekRangeTitle: String {
        guard let start = weekDays.first, let end = weekDays.last else { return "" }
        let startText = start.formatted(.dateTime.month(.abbreviated).day())
        let endText = end.formatted(.dateTime.month(.abbreviated).day())
        return "\(startText) – \(endText)"
    }

    private var selectedDayTitle: String {
        selectedDayTitle(for: selectedDay)
    }

    private func selectedDayTitle(for day: Date) -> String {
        if calendar.isDateInToday(day) {
            return "Today · \(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))"
        }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func weekdayInitial(_ day: Date) -> String {
        let weekday = calendar.component(.weekday, from: day)
        let labels = ["S", "M", "T", "W", "T", "F", "S"]
        return labels[max(0, min(6, weekday - 1))]
    }

    private func dayNumber(_ day: Date) -> String {
        "\(calendar.component(.day, from: day))"
    }

    private func hourLabel(_ hour: Int) -> String {
        let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return Self.hourFormatter.string(from: date)
    }

    private func selectDay(_ day: Date) {
        let start = calendar.startOfDay(for: day)
        guard !calendar.isDate(start, inSameDayAs: selectedDay) else { return }
        withAnimation(.snappy(duration: 0.25)) {
            selectedDay = start
        }
    }

    private func shiftWeek(_ delta: Int) {
        guard let target = calendar.date(byAdding: .day, value: delta * 7, to: selectedDay) else {
            return
        }
        selectDay(target)
    }

    private func targetHour(for day: Date) -> Int {
        let blocks = WeekCalendar.blocks(on: day, from: acceptedRecords, calendar: calendar)
        if let earliest = blocks.map({ calendar.component(.hour, from: $0.offer.startTime) }).min() {
            return max(0, earliest - 1)
        }
        if calendar.isDateInToday(day) {
            return max(0, calendar.component(.hour, from: Date()) - 1)
        }
        return 8
    }

    private func blockOffsetTop(_ record: ActivityRecord) -> CGFloat {
        let start = max(record.offer.startTime, dayStart)
        let seconds = max(0, start.timeIntervalSince(dayStart))
        return CGFloat(seconds / 3600) * hourHeight + 2
    }

    private func blockCardHeight(_ record: ActivityRecord) -> CGFloat {
        let start = max(record.offer.startTime, dayStart)
        let end = min(record.offer.endTime, dayEnd)
        let hours = max(0, end.timeIntervalSince(start) / 3600)
        return max(36, CGFloat(hours) * hourHeight - 4)
    }
}

#Preview {
    NavigationStack {
        WeeklyCalendarView()
            .environment(FlexbotModel.preview())
    }
}
