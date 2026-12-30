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

    @Test func weekCalendarStartsOnMondayAndFiltersAcceptedBlocksByDay() {
        let calendar = scheduleCalendar()
        // Wednesday June 17, 2026.
        let wednesday = scheduleDate(day: 17, hour: 12)
        let monday = WeekCalendar.mondayStart(of: wednesday, calendar: calendar)
        #expect(monday == scheduleDate(day: 15, hour: 0))

        let days = WeekCalendar.weekDays(containing: wednesday, calendar: calendar)
        #expect(days.count == 7)
        #expect(days.first == scheduleDate(day: 15, hour: 0))
        #expect(days.last == scheduleDate(day: 21, hour: 0))

        let offerStart = scheduleDate(day: 18, hour: 10)
        let offer = BlockOffer(
            offerId: "calendar-offer",
            warehouseId: "dlv2",
            warehouseName: "DLV2",
            locationDetail: nil,
            pay: 92,
            currencyCode: "USD",
            startTime: offerStart,
            endTime: offerStart.addingTimeInterval(4 * 60 * 60),
            isSurge: false,
            receivedAt: scheduleDate(day: 17, hour: 12),
            source: .live
        )
        let accepted = ActivityRecord(
            id: ActivityRecord.deviceID(offerId: "calendar-offer"),
            offer: offer,
            outcome: .accepted,
            reason: "Accepted automatically",
            timestamp: offerStart
        )
        let skipped = ActivityRecord(
            id: ActivityRecord.deviceID(offerId: "skipped-offer"),
            offer: offer,
            outcome: .skipped,
            reason: "Below $70 minimum",
            timestamp: offerStart
        )

        let dayBlocks = WeekCalendar.blocks(
            on: scheduleDate(day: 18, hour: 0),
            from: [accepted, skipped],
            calendar: calendar
        )
        #expect(dayBlocks.map(\.id) == [accepted.id])
        #expect(
            WeekCalendar.blocks(
                on: scheduleDate(day: 19, hour: 0),
                from: [accepted],
                calendar: calendar
            ).isEmpty
        )
    }

    @Test func scheduleTimelineSegmentsCoverOvernightAndQuietHours() {
        let allDay = DaySchedule.timelineSegments(start: 0, end: 0)
        #expect(allDay == [CalendarTimelineSegment(startFraction: 0, lengthFraction: 1)])

        let daytime = DaySchedule.timelineSegments(start: 6 * 60, end: 22 * 60)
        #expect(daytime.count == 1)
        #expect(daytime[0].startFraction == 0.25)
        #expect(abs(daytime[0].lengthFraction - (16.0 / 24.0)) < 0.0001)

        let overnight = DaySchedule.timelineSegments(start: 22 * 60, end: 6 * 60)
        #expect(overnight.count == 2)
        #expect(abs(overnight[0].startFraction - (22.0 / 24.0)) < 0.0001)
        #expect(abs(overnight[0].lengthFraction - (2.0 / 24.0)) < 0.0001)
        #expect(overnight[1].startFraction == 0)
        #expect(overnight[1].lengthFraction == 0.25)

        let day = DaySchedule(
            isEnabled: true,
            startMinutes: 6 * 60,
            endMinutes: 22 * 60,
            quietHoursEnabled: true,
            quietStartMinutes: 12 * 60,
            quietEndMinutes: 13 * 60
        )
        #expect(day.scanningTimelineSegments.count == 2)
        #expect(day.quietTimelineSegments.count == 1)
        #expect(abs(day.quietTimelineSegments[0].startFraction - 0.5) < 0.0001)
    }

    @Test func multipleWindowsMergeAndQuietHoursSubtractFromAll() {
        let day = DaySchedule(
            isEnabled: true,
            windows: [
                ScheduleWindow(startMinutes: 6 * 60, endMinutes: 10 * 60),
                ScheduleWindow(startMinutes: 9 * 60, endMinutes: 12 * 60),
                ScheduleWindow(startMinutes: 15 * 60, endMinutes: 18 * 60)
            ],
            quietHoursEnabled: true,
            quietStartMinutes: 16 * 60,
            quietEndMinutes: 17 * 60
        )

        #expect(day.mergedScanIntervals == [
            ScheduleMinuteInterval(startMinutes: 6 * 60, endMinutes: 12 * 60),
            ScheduleMinuteInterval(startMinutes: 15 * 60, endMinutes: 18 * 60)
        ])
        #expect(day.effectiveScanIntervals == [
            ScheduleMinuteInterval(startMinutes: 6 * 60, endMinutes: 12 * 60),
            ScheduleMinuteInterval(startMinutes: 15 * 60, endMinutes: 16 * 60),
            ScheduleMinuteInterval(startMinutes: 17 * 60, endMinutes: 18 * 60)
        ])
        #expect(day.activeTimelineSegments.count == 3)

        #expect(day.allows(minuteOfDay: 8 * 60))
        #expect(day.allows(minuteOfDay: 10 * 60 + 30))
        #expect(!day.allows(minuteOfDay: 12 * 60 + 30))
        #expect(!day.allows(minuteOfDay: 16 * 60 + 30))
        #expect(day.allows(minuteOfDay: 17 * 60 + 30))
        #expect(day.pauseReason(minuteOfDay: 12 * 60 + 30) == "Outside your scanning windows.")
        #expect(day.pauseReason(minuteOfDay: 16 * 60 + 30) == "Quiet hours are on.")
    }

    @Test func nextAllowedStartFindsNextWindowOrAfterQuietHours() {
        let calendar = scheduleCalendar()
        var schedule = ScheduleSettings()
        schedule.isEnabled = true
        let day = DaySchedule(
            isEnabled: true,
            windows: [
                ScheduleWindow(startMinutes: 6 * 60, endMinutes: 9 * 60),
                ScheduleWindow(startMinutes: 20 * 60, endMinutes: 22 * 60)
            ],
            quietHoursEnabled: true,
            quietStartMinutes: 7 * 60,
            quietEndMinutes: 8 * 60
        )
        schedule.weekday = day
        schedule.weekend = day

        let gapNext = schedule.nextAllowedStart(
            after: scheduleDate(day: 15, hour: 10),
            calendar: calendar
        )
        #expect(gapNext == scheduleDate(day: 15, hour: 20))

        let quietNext = schedule.nextAllowedStart(
            after: scheduleDate(day: 15, hour: 7, minute: 30),
            calendar: calendar
        )
        #expect(quietNext == scheduleDate(day: 15, hour: 8))
    }

    @Test func decodesLegacySingleWindowSchedule() throws {
        let legacy = """
        {
          "isEnabled": true,
          "startMinutes": 420,
          "endMinutes": 1200,
          "quietHoursEnabled": true,
          "quietStartMinutes": 720,
          "quietEndMinutes": 780
        }
        """
        let decoded = try JSONDecoder().decode(DaySchedule.self, from: Data(legacy.utf8))
        #expect(decoded.isEnabled)
        #expect(decoded.windows.count == 1)
        #expect(decoded.windows[0].startMinutes == 420)
        #expect(decoded.windows[0].endMinutes == 1200)
        #expect(decoded.quietHoursEnabled)
        #expect(decoded.quietStartMinutes == 720)
        #expect(decoded.quietEndMinutes == 780)
        #expect(decoded.allows(minuteOfDay: 8 * 60))
        #expect(!decoded.allows(minuteOfDay: 12 * 60 + 30))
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
        schedule.weekday.windows[0].startMinutes = 7 * 60
        schedule.weekday.windows[0].endMinutes = 20 * 60
        schedule.weekday.windows.append(
            ScheduleWindow(startMinutes: 21 * 60, endMinutes: 23 * 60)
        )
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
