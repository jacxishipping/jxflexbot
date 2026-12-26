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

            Text("Set when Flexbot hunts during the week, when it stays quiet, and when your daily digest arrives.")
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
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Daily digest")
                        .font(.flexTitle(16, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("A summary of scans, matches, accepted blocks and estimated earnings sent to Telegram each day.")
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

                if !model.isTelegramConnected {
                    Text("Link Telegram in Settings to receive the daily digest.")
                        .font(.flexBody(12, weight: .medium))
                        .foregroundStyle(FlexbotTheme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                } else if model.isCloudWorkerPaired {
                    Text("The paired cloud worker sends the digest even when this phone is closed.")
                        .font(.flexBody(12))
                        .foregroundStyle(FlexbotTheme.faintInk)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Keep Flexbot open or connect a cloud worker so the digest can be sent.")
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
                    quiet ? "Quiet hours" : "Outside scan window",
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
        let end = FlexFormatters.clockTime(minutes: profile.endMinutes)
        return (
            "Scanning allowed now",
            "Flexbot is inside today's window. It will pause again around \(end) or at your next quiet hours.",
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
                    Text("Scanning window")
                        .font(.flexBody(14, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("Flexbot only polls between these times.")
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
                timeRow(label: "Starts", binding: timeBinding(\.startMinutes))
                timeRow(label: "Ends", binding: timeBinding(\.endMinutes))

                if day.startMinutes == day.endMinutes {
                    Text("Same start and end time means all day.")
                        .font(.flexBody(11))
                        .foregroundStyle(FlexbotTheme.faintInk)
                } else if day.startMinutes > day.endMinutes {
                    Text("This window runs overnight into the next day.")
                        .font(.flexBody(11))
                        .foregroundStyle(FlexbotTheme.faintInk)
                }
            }

            Divider()
                .overlay(FlexbotTheme.hairline)

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Quiet hours")
                        .font(.flexBody(14, weight: .semibold))
                        .foregroundStyle(FlexbotTheme.ink)
                    Text("Pauses polling during this period even inside the scanning window.")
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
        }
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

#Preview {
    ScheduleView()
        .environment(FlexbotModel.preview())
}
