//
//  ScheduleView.swift
//  Flexbot
//

import SwiftUI

struct ScheduleView: View {
    @Environment(FlexbotModel.self) private var model

    private var weekdayBinding: Binding<DaySchedule> {
        Binding(
            get: { model.schedule.weekday },
            set: { newValue in
                var copy = model.schedule
                copy.weekday = newValue
                model.schedule = copy
            }
        )
    }

    private var weekendBinding: Binding<DaySchedule> {
        Binding(
            get: { model.schedule.weekend },
            set: { newValue in
                var copy = model.schedule
                copy.weekend = newValue
                model.schedule = copy
            }
        )
    }

    private var scheduleEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.schedule.isEnabled },
            set: { newValue in
                var copy = model.schedule
                copy.isEnabled = newValue
                model.schedule = copy
            }
        )
    }

    private var digestEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.schedule.dailyDigestEnabled },
            set: { newValue in
                var copy = model.schedule
                copy.dailyDigestEnabled = newValue
                model.schedule = copy
            }
        )
    }

    private var digestTimeBinding: Binding<Date> {
        Binding(
            get: { FlexFormatters.date(fromMinutes: model.schedule.dailyDigestMinutes) },
            set: { newValue in
                var copy = model.schedule
                copy.dailyDigestMinutes = FlexFormatters.minutes(from: newValue)
                model.schedule = copy
            }
        )
    }

    private var weeklySummaryEnabledBinding: Binding<Bool> {
        Binding(
            get: { model.schedule.weeklySummary != nil },
            set: { newValue in
                var copy = model.schedule
                if newValue {
                    if copy.weeklySummary == nil {
                        copy.weeklySummary = WeeklySummarySettings()
                    }
                } else {
                    copy.weeklySummary = nil
                }
                model.schedule = copy
            }
        )
    }

    private var weeklySummaryWeekdayBinding: Binding<Int> {
        Binding(
            get: { model.schedule.weeklySummary?.weekday ?? 2 },
            set: { newValue in
                var copy = model.schedule
                var weekly = copy.weeklySummary ?? WeeklySummarySettings()
                weekly.weekday = WeeklySummaryWeekday.normalized(newValue)
                copy.weeklySummary = weekly
                model.schedule = copy
            }
        )
    }

    private var weeklySummaryTimeBinding: Binding<Date> {
        Binding(
            get: {
                FlexFormatters.date(
                    fromMinutes: model.schedule.weeklySummary?.minutes ?? WeeklySummarySettings().minutes
                )
            },
            set: { newValue in
                var copy = model.schedule
                var weekly = copy.weeklySummary ?? WeeklySummarySettings()
                weekly.minutes = FlexFormatters.minutes(from: newValue)
                copy.weeklySummary = weekly
                model.schedule = copy
            }
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FlexbotBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        statusPanel
                        masterPanel
                        DaySchedulePanel(
                            title: "Weekdays",
                            subtitle: "Monday – Friday",
                            systemImage: "briefcase.fill",
                            day: weekdayBinding
                        )
                        DaySchedulePanel(
                            title: "Weekends",
                            subtitle: "Saturday – Sunday",
                            systemImage: "sun.max.fill",
                            day: weekendBinding
                        )
                        digestPanel
                        Text("Changes apply immediately to hunting on this phone and to the paired cloud worker. Use Snooze to pause scanning for 15, 30 or 60 minutes.")
                            .font(.flexBody(12))
                            .foregroundStyle(FlexbotTheme.faintInk)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, FlexbotTheme.pagePadding)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Schedule")
            .toolbarTitleDisplayMode(.inline)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Schedule")
                .font(.flexDisplay(32))
                .foregroundStyle(FlexbotTheme.ink)

            Text("Set when Flexbot hunts during the week, when it stays quiet, and when your Telegram digests arrive.")
                .font(.flexBody(14))
                .foregroundStyle(FlexbotTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var statusPanel: some View {
        FilterPanel {
            TimelineView(.periodic(from: Date(), by: 30)) { context in
                let info = scheduleStatus(at: context.date)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 10) {
                        StatusPill(
                            text: info.pill,
                            systemImage: info.icon,
                            tint: info.tint,
                            filled: info.isAllowed
                        )
                        Spacer(minLength: 8)
                        SnoozeMenuButton()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(info.title)
                            .font(.flexBody(16, weight: .semibold))
                            .foregroundStyle(info.tint == FlexbotTheme.coral ? FlexbotTheme.coral : FlexbotTheme.ink)
                        Text(info.detail)
                            .font(.flexBody(13))
                            .foregroundStyle(FlexbotTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let snoozeText = model.snoozeUntilText {
                        HStack(spacing: 7) {
                            Image(systemName: "moon.zzz.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(FlexbotTheme.amber)
                            Text("Snoozed until \(snoozeText). Flexbot resumes automatically.")
                                .font(.flexBody(12, weight: .medium))
                                .foregroundStyle(FlexbotTheme.amber)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
    }

    private var masterPanel: some View {
        FilterPanel {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Use weekly schedule")
                        .font(.flexTitle(16, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("When off, Flexbot scans whenever it is running. When on, polling pauses outside your windows and resumes automatically at the next one.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("Use weekly schedule", isOn: scheduleEnabledBinding)
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                    .accessibilityLabel("Use weekly schedule")
            }

            if model.schedule.isEnabled {
                Text(model.schedule.weekSummaryText())
                    .font(.flexBody(12, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var digestPanel: some View {
        FilterPanel {
            VStack(alignment: .leading, spacing: 3) {
                Text("Telegram digests")
                    .font(.flexTitle(16, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)
                Text("Daily and weekly summaries sent to Telegram.")
                    .font(.flexBody(12))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Daily digest")
                        .font(.flexBody(14, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("A summary of scans, matches, accepted blocks and estimated earnings sent each day.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("Daily digest", isOn: digestEnabledBinding)
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                    .accessibilityLabel("Daily digest")
            }

            if model.schedule.dailyDigestEnabled {
                HStack(spacing: 12) {
                    Text("Send at")
                        .font(.flexBody(14, weight: .medium))
                        .foregroundStyle(FlexbotTheme.ink)
                    Spacer(minLength: 8)
                    DatePicker(
                        "Send at",
                        selection: digestTimeBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                }
            }

            Divider()
                .overlay(FlexbotTheme.hairline)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Weekly summary")
                        .font(.flexBody(14, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("Compares this week with the previous week, including goal progress and your top-performing warehouse.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("Weekly summary", isOn: weeklySummaryEnabledBinding)
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                    .accessibilityLabel("Weekly summary")
            }

            if model.schedule.weeklySummary != nil {
                HStack(spacing: 12) {
                    Text("Day")
                        .font(.flexBody(14, weight: .medium))
                        .foregroundStyle(FlexbotTheme.ink)
                    Spacer(minLength: 8)
                    Picker("Day", selection: weeklySummaryWeekdayBinding) {
                        ForEach(WeeklySummaryWeekday.orderedWeekdays, id: \.self) { weekday in
                            Text(WeeklySummaryWeekday.name(for: weekday)).tag(weekday)
                        }
                    }
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                    .accessibilityLabel("Weekly summary weekday")
                }

                HStack(spacing: 12) {
                    Text("Send at")
                        .font(.flexBody(14, weight: .medium))
                        .foregroundStyle(FlexbotTheme.ink)
                    Spacer(minLength: 8)
                    DatePicker(
                        "Send at",
                        selection: weeklySummaryTimeBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                }
            }

            if model.schedule.dailyDigestEnabled || model.schedule.weeklySummary != nil {
                if !model.isTelegramConnected {
                    Text("Link Telegram in Settings to receive Telegram digests.")
                        .font(.flexBody(12, weight: .medium))
                        .foregroundStyle(FlexbotTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                } else if model.isCloudWorkerPaired {
                    Text("The paired cloud worker sends digests even when this phone is closed.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.faintInk)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Keep Flexbot open or connect a cloud worker so digests can be sent.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.faintInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func scheduleStatus(at date: Date) -> (title: String, detail: String, pill: String, icon: String, tint: Color, isAllowed: Bool) {
        if let until = model.activeSnoozeUntil, until > date {
            let time = until.formatted(date: .omitted, time: .shortened)
            return (
                "Snoozed",
                "Scanning is paused until \(time). Flexbot resumes automatically.",
                "Snoozed",
                "moon.zzz.fill",
                FlexbotTheme.amber,
                false
            )
        }

        guard model.schedule.isEnabled else {
            return (
                "Schedule is off",
                "Flexbot scans whenever it is running. Turn on the weekly schedule to set scanning windows and quiet hours.",
                "Always on",
                "infinity",
                FlexbotTheme.mutedInk,
                true
            )
        }

        if let reason = model.schedule.pauseReason(at: date) {
            if let next = model.schedule.nextAllowedStart(after: date) {
                let time = next.formatted(date: .omitted, time: .shortened)
                let quiet = reason.localizedCaseInsensitiveContains("quiet")
                return (
                    quiet ? "Quiet hours" : "Outside scan windows",
                    "\(reason) The next window starts at \(time) and Flexbot resumes automatically.",
                    "Paused",
                    quiet ? "moon.fill" : "calendar.badge.clock",
                    FlexbotTheme.amber,
                    false
                )
            }
            return (
                "Scanning paused",
                "\(reason) No scanning window is scheduled in the next week.",
                "Paused",
                "calendar.badge.exclamationmark",
                FlexbotTheme.coral,
                false
            )
        }

        let profile = model.schedule.profile(for: date)
        let minute = model.schedule.minuteOfDay(for: date, calendar: Calendar.current)
        if let interval = profile.effectiveScanIntervals.first(where: {
            minute >= $0.startMinutes && minute < $0.endMinutes
        }) {
            let end = interval.endMinutes >= 1440
                ? "midnight"
                : FlexFormatters.clockTime(minutes: interval.endMinutes)
            return (
                "Scanning allowed now",
                "Flexbot is inside an active window. It will pause again around \(end) or at your next quiet hours.",
                "Hunting",
                "checkmark.circle.fill",
                FlexbotTheme.mint,
                true
            )
        }
        return (
            "Scanning allowed now",
            "Flexbot is inside an active scanning window.",
            "Hunting",
            "checkmark.circle.fill",
            FlexbotTheme.mint,
            true
        )
    }
}

private struct DaySchedulePanel: View {
    let title: String
    let subtitle: String
    let systemImage: String
    @Binding var day: DaySchedule

    private func timeBinding(_ keyPath: WritableKeyPath<DaySchedule, Int>) -> Binding<Date> {
        Binding(
            get: { FlexFormatters.date(fromMinutes: day[keyPath: keyPath]) },
            set: { newValue in
                var copy = day
                copy[keyPath: keyPath] = FlexFormatters.minutes(from: newValue)
                day = copy
            }
        )
    }

    private func windowBinding(
        id: UUID,
        keyPath: WritableKeyPath<ScheduleWindow, Int>
    ) -> Binding<Date> {
        Binding(
            get: {
                let minutes = day.windows.first(where: { $0.id == id })?[keyPath: keyPath] ?? 0
                return FlexFormatters.date(fromMinutes: minutes)
            },
            set: { newValue in
                guard let index = day.windows.firstIndex(where: { $0.id == id }) else { return }
                var copy = day
                copy.windows[index][keyPath: keyPath] = FlexFormatters.minutes(from: newValue)
                day = copy
            }
        )
    }

    var body: some View {
        FilterPanel {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 10) {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.amber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.flexTitle(16, weight: .semibold))
                            .foregroundStyle(FlexbotTheme.ink)
                        Text(subtitle)
                            .font(.flexBody(12))
                            .foregroundStyle(FlexbotTheme.mutedInk)
                    }
                }

                Spacer(minLength: 8)

                StatusPill(
                    text: day.isEnabled ? "Scanning on" : "Off",
                    systemImage: day.isEnabled ? "calendar.badge.clock" : "calendar.badge.minus",
                    tint: day.isEnabled ? FlexbotTheme.mint : FlexbotTheme.mutedInk
                )
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Scanning windows")
                        .font(.flexBody(14, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("Flexbot only polls during these windows. Overlapping windows merge together.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("Scan \(title)", isOn: $day.isEnabled)
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                    .accessibilityLabel("Scan on \(title)")
            }

            if day.isEnabled {
                if day.windows.isEmpty {
                    Text("No scanning windows yet. Add one to start scanning on these days.")
                        .font(.flexBody(12, weight: .medium))
                        .foregroundStyle(FlexbotTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(spacing: 10) {
                        ForEach($day.windows) { $window in
                            let index = day.windows.firstIndex(where: { $0.id == window.id }) ?? 0
                            windowEditor(index: index, windowId: window.id, window: window)
                        }
                    }
                }

                Button(action: addWindow) {
                    Label("Add window", systemImage: "plus.circle.fill")
                        .font(.flexBody(13, weight: .bold))
                        .foregroundStyle(FlexbotTheme.amber)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .accessibilityHint("Adds another scanning window.")
            }

            Divider()
                .overlay(FlexbotTheme.hairline)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Quiet hours")
                        .font(.flexBody(14, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("Pauses polling during this period even inside any scanning window.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("Quiet hours \(title)", isOn: $day.quietHoursEnabled)
                    .labelsHidden()
                    .tint(FlexbotTheme.amber)
                    .accessibilityLabel("Quiet hours on \(title)")
            }

            if day.quietHoursEnabled {
                timeRow(label: "Quiet from", binding: timeBinding(\.quietStartMinutes))
                timeRow(label: "Quiet until", binding: timeBinding(\.quietEndMinutes))
                if day.quietStartMinutes == day.quietEndMinutes {
                    Text("Same start and end time means quiet all day.")
                        .font(.flexBody(11))
                        .foregroundStyle(FlexbotTheme.faintInk)
                }
            }

            Divider()
                .overlay(FlexbotTheme.hairline)

            combinedPreview
        }
    }

    private func windowEditor(index: Int, windowId: UUID, window: ScheduleWindow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                Text("Window \(index + 1)")
                    .font(.flexBody(12, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.mutedInk)
                Spacer(minLength: 8)
                Button {
                    removeWindow(windowId)
                } label: {
                    Label("Remove", systemImage: "minus.circle.fill")
                        .font(.flexBody(12, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.coral)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove window \(index + 1)")
            }

            timeRow(
                label: "Starts",
                binding: windowBinding(id: windowId, keyPath: \.startMinutes)
            )
            timeRow(
                label: "Ends",
                binding: windowBinding(id: windowId, keyPath: \.endMinutes)
            )

            if window.startMinutes == window.endMinutes {
                Text("Same start and end time means all day.")
                    .font(.flexBody(11))
                    .foregroundStyle(FlexbotTheme.faintInk)
            } else if window.startMinutes > window.endMinutes {
                Text("This window runs overnight into the next day.")
                    .font(.flexBody(11))
                    .foregroundStyle(FlexbotTheme.faintInk)
            }
        }
        .padding(10)
        .background(
            FlexbotTheme.surfaceSoft,
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
        }
    }

    private var combinedPreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("Combined preview")
                    .font(.flexBody(13, weight: .semibold))
                    .foregroundStyle(FlexbotTheme.ink)

                Spacer(minLength: 6)

                HStack(spacing: 5) {
                    Circle().fill(FlexbotTheme.amber).frame(width: 6, height: 6)
                    Text("Active")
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

            ScheduleDayPreview(day: day)

            Text(previewCaption)
                .font(.flexBody(11))
                .foregroundStyle(FlexbotTheme.faintInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var previewCaption: String {
        guard day.isEnabled else {
            return "Scanning is off for these days."
        }
        guard !day.windows.isEmpty else {
            return "No scanning windows are set."
        }
        let activeMinutes = day.effectiveScanIntervals.reduce(0) {
            $0 + ($1.endMinutes - $1.startMinutes)
        }
        let windowLabel = day.windows.count == 1 ? "1 window" : "\(day.windows.count) windows"
        return "\(windowLabel) merged · \(FlexFormatters.duration(minutes: activeMinutes)) active per day"
    }

    private func addWindow() {
        var copy = day
        if let last = copy.windows.last {
            let start = (last.endMinutes + 60) % 1440
            let end = (start + 120) % 1440
            copy.windows.append(ScheduleWindow(startMinutes: start, endMinutes: end))
        } else {
            copy.windows.append(
                ScheduleWindow(startMinutes: 6 * 60, endMinutes: 22 * 60)
            )
        }
        day = copy
    }

    private func removeWindow(_ id: UUID) {
        var copy = day
        copy.windows.removeAll { $0.id == id }
        day = copy
    }

    private func timeRow(label: String, binding: Binding<Date>) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.flexBody(14, weight: .medium))
                .foregroundStyle(FlexbotTheme.ink)
            Spacer(minLength: 8)
            DatePicker(label, selection: binding, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .tint(FlexbotTheme.amber)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            FlexbotTheme.surfaceRaised,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
        }
    }
}

private struct ScheduleDayPreview: View {
    let day: DaySchedule

    private var activeSegments: [CalendarTimelineSegment] {
        day.isEnabled ? day.activeTimelineSegments : []
    }

    private var quietSegments: [CalendarTimelineSegment] {
        day.isEnabled ? day.quietTimelineSegments : []
    }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(FlexbotTheme.surface)
                        .frame(height: 20)

                    ForEach(Array(activeSegments.enumerated()), id: \.offset) { _, segment in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(FlexbotTheme.amber)
                            .frame(
                                width: max(2, geometry.size.width * CGFloat(segment.lengthFraction)),
                                height: 20
                            )
                            .offset(x: geometry.size.width * CGFloat(segment.startFraction))
                    }

                    ForEach(Array(quietSegments.enumerated()), id: \.offset) { _, segment in
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(FlexbotTheme.mutedInk.opacity(0.55))
                            .frame(
                                width: max(2, geometry.size.width * CGFloat(segment.lengthFraction)),
                                height: 20
                            )
                            .offset(x: geometry.size.width * CGFloat(segment.startFraction))
                    }
                }
            }
            .frame(height: 20)
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(FlexbotTheme.hairline, lineWidth: 1)
            }

            HStack(spacing: 0) {
                Text("12 AM")
                Spacer()
                Text("6 AM")
                Spacer()
                Text("12 PM")
                Spacer()
                Text("6 PM")
                Spacer()
                Text("12 AM")
            }
            .font(.flexBody(9, weight: .medium))
            .foregroundStyle(FlexbotTheme.faintInk)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Combined active windows preview")
    }
}

#Preview {
    ScheduleView()
        .environment(FlexbotModel.preview())
}
