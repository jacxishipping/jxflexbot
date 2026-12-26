//
//  ScheduleTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

private func scheduleCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    calendar.firstWeekday = 1
    return calendar
}

private func scheduleDate(day: Int, hour: Int, minute: Int = 0) -> Date {
    var components = DateComponents()
    components.year = 2026
    components.month = 6
    components.day = day
    components.hour = hour
    components.minute = minute
    components.timeZone = TimeZone(secondsFromGMT: 0)
    return scheduleCalendar().date(from: components)!
}

@Suite("Schedule and snooze")
struct ScheduleTests {
    @Test func weekdaysAndWeekendsUseSeparateWindows() {
        let calendar = scheduleCalendar()
        var schedule = ScheduleSettings()
        schedule.isEnabled = true
        schedule.weekday = DaySchedule(
            isEnabled: true,
            startMinutes: 6 * 60,
            endMinutes: 22 * 60
        )
        schedule.weekend = DaySchedule(
            isEnabled: false,
            startMinutes: 8 * 60,
            endMinutes: 12 * 60
        )

        // Monday June 15 and Saturday June 20, 2026.
        #expect(schedule.allows(scheduleDate(day: 15, hour: 10), calendar: calendar))
        #expect(!schedule.allows(scheduleDate(day: 20, hour: 10), calendar: calendar))

        schedule.weekend.isEnabled = true
        #expect(schedule.allows(scheduleDate(day: 20, hour: 10), calendar: calendar))
        #expect(!schedule.allows(scheduleDate(day: 20, hour: 13), calendar: calendar))
    }

    @Test func quietHoursPauseInsideScanningWindow() {
        let calendar = scheduleCalendar()
        let day = DaySchedule(
            isEnabled: true,
            startMinutes: 6 * 60,
            endMinutes: 22 * 60,
            quietHoursEnabled: true,
            quietStartMinutes: 12 * 60,
            quietEndMinutes: 13 * 60
        )

        #expect(day.allows(minuteOfDay: 10 * 60))
        #expect(!day.allows(minuteOfDay: 12 * 60 + 30))
        #expect(day.allows(minuteOfDay: 13 * 60))
        #expect(!day.allows(minuteOfDay: 22 * 60))

        var schedule = ScheduleSettings()
        schedule.isEnabled = true
        schedule.weekday = day
        schedule.weekend = day
        #expect(schedule.pauseReason(at: scheduleDate(day: 15, hour: 12, minute: 30), calendar: calendar) != nil)
        #expect(schedule.pauseReason(at: scheduleDate(day: 15, hour: 10), calendar: calendar) == nil)
    }

    @Test func overnightWindowAndNextAllowedStart() {
        let calendar = scheduleCalendar()
        var schedule = ScheduleSettings()
        schedule.isEnabled = true
        schedule.weekday = DaySchedule(
            isEnabled: true,
            startMinutes: 22 * 60,
            endMinutes: 6 * 60
        )
        schedule.weekend = DaySchedule(
            isEnabled: true,
            startMinutes: 22 * 60,
            endMinutes: 6 * 60
        )

        #expect(schedule.allows(scheduleDate(day: 15, hour: 23), calendar: calendar))
        #expect(schedule.allows(scheduleDate(day: 16, hour: 5), calendar: calendar))
        #expect(!schedule.allows(scheduleDate(day: 16, hour: 7), calendar: calendar))

        let next = schedule.nextAllowedStart(after: scheduleDate(day: 16, hour: 7), calendar: calendar)
        #expect(next == scheduleDate(day: 16, hour: 22))
    }

    @Test func disabledScheduleAlwaysAllows() {
        let calendar = scheduleCalendar()
        var schedule = ScheduleSettings()
        schedule.isEnabled = false
        schedule.weekday = DaySchedule(isEnabled: false)

        #expect(schedule.allows(scheduleDate(day: 15, hour: 3), calendar: calendar))
        #expect(schedule.pauseReason(at: scheduleDate(day: 15, hour: 3), calendar: calendar) == nil)
    }

    @Test func sessionStorePersistsScheduleSnoozeAndDigest() {
        let suite = "FlexbotTests.Schedule.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.scheduleTests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
        }

        var schedule = ScheduleSettings()
        schedule.isEnabled = true
        schedule.weekday.startMinutes = 7 * 60
        schedule.weekday.endMinutes = 20 * 60
        schedule.weekday.quietHoursEnabled = true
        schedule.weekend.isEnabled = false
        schedule.dailyDigestEnabled = true
        schedule.dailyDigestMinutes = 20 * 60 + 30

        #expect(store.loadSchedule() == .default)
        store.saveSchedule(schedule)
        #expect(store.loadSchedule() == schedule)

        #expect(store.loadLocalSnoozeUntil() == nil)
        let snooze = scheduleDate(day: 15, hour: 12, minute: 30)
        store.saveLocalSnoozeUntil(snooze)
        #expect(store.loadLocalSnoozeUntil() == snooze)
        store.saveLocalSnoozeUntil(nil)
        #expect(store.loadLocalSnoozeUntil() == nil)

        #expect(store.loadLastDigestDayKey() == nil)
        store.saveLastDigestDayKey("2026-06-15")
        #expect(store.loadLastDigestDayKey() == "2026-06-15")
    }
}
