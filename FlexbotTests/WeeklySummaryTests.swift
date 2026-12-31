//
//  WeeklySummaryTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

private func summaryCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    calendar.firstWeekday = 1
    return calendar
}

private func summaryDate(day: Int, month: Int = 6, hour: Int = 12) -> Date {
    var components = DateComponents()
    components.year = 2026
    components.month = month
    components.day = day
    components.hour = hour
    components.timeZone = TimeZone(secondsFromGMT: 0)
    return summaryCalendar().date(from: components)!
}

@Suite("Weekly summary")
struct WeeklySummaryTests {
    @Test func scheduleWeeklySummaryPersistsAndOldSchedulesStillDecode() throws {
        let legacy = """
        {
          "isEnabled": true,
          "weekday": { "isEnabled": true, "startMinutes": 360, "endMinutes": 1320 },
          "weekend": { "isEnabled": true, "startMinutes": 360, "endMinutes": 1320 },
          "dailyDigestEnabled": true,
          "dailyDigestMinutes": 1260
        }
        """
        let decoded = try JSONDecoder().decode(ScheduleSettings.self, from: Data(legacy.utf8))
        #expect(decoded.weeklySummary == nil)

        var schedule = ScheduleSettings()
        schedule.weeklySummary = WeeklySummarySettings(weekday: 3, minutes: 10 * 60 + 30)
        let data = try JSONEncoder().encode(schedule)
        let roundTrip = try JSONDecoder().decode(ScheduleSettings.self, from: data)
        #expect(roundTrip.weeklySummary?.weekday == 3)
        #expect(roundTrip.weeklySummary?.minutes == 10 * 60 + 30)
    }

    @Test func computesWeekComparisonGoalAndTopWarehouse() throws {
        let calendar = summaryCalendar()
        let now = summaryDate(day: 17) // Wednesday June 17, 2026; week starts Sunday June 14

        let localDays: [String: ActivityDayStats] = [
            "2026-06-15": ActivityDayStats(scans: 10, offersSeen: 2, matches: 1, secured: 1, earnings: 100),
            "2026-06-08": ActivityDayStats(scans: 20, offersSeen: 4, matches: 2, secured: 1, earnings: 80)
        ]
        let workerDays: [String: ActivityDayStats] = [
            "2026-06-16": ActivityDayStats(scans: 5, offersSeen: 1, matches: 1, secured: 1, earnings: 50)
        ]

        let acceptedOffer = BlockOffer(
            offerId: "weekly-offer",
            warehouseId: "dlv2",
            warehouseName: "DLV2 · North Valley Station",
            locationDetail: nil,
            pay: 150,
            currencyCode: "USD",
            startTime: summaryDate(day: 18, hour: 10),
            endTime: summaryDate(day: 18, hour: 14),
            isSurge: false,
            receivedAt: summaryDate(day: 15),
            source: .live
        )
        let acceptedRecord = ActivityRecord(
            id: ActivityRecord.workerID(offerId: "weekly-offer"),
            offer: acceptedOffer,
            outcome: .accepted,
            reason: "Accepted automatically",
            timestamp: summaryDate(day: 15, hour: 9)
        )

        let data = try #require(
            WeeklySummaryCalculator.data(
                now: now,
                localDays: localDays,
                workerDays: workerDays,
                goal: 400,
                records: [acceptedRecord],
                calendar: calendar
            )
        )
        #expect(data.thisWeek.scans == 15)
        #expect(data.thisWeek.blocksAccepted == 2)
        #expect(data.thisWeek.estimatedEarnings == 150)
        #expect(data.previousWeek.scans == 20)
        #expect(data.previousWeek.blocksAccepted == 1)
        #expect(data.previousWeek.estimatedEarnings == 80)
        #expect(data.topWarehouse == WeeklyTopWarehouse(name: "DLV2 · North Valley Station", earnings: 150))

        let text = TelegramMessageFormatter.weeklySummaryText(data)
        #expect(text.contains("This week"))
        #expect(text.contains("Previous week"))
        #expect(text.contains("Scans: 15"))
        #expect(text.contains("Blocks accepted: 2"))
        #expect(text.contains("Estimated earnings: $150"))
        #expect(text.contains("earnings +$70"))
        #expect(text.contains("Weekly goal: $400"))
        #expect(text.contains("38% reached"))
        #expect(text.contains("$250 to go"))
        #expect(text.contains("Top warehouse: DLV2 · North Valley Station ($150)"))
    }

    @Test func scheduledDateAndWeekKeyUseChosenWeekdayAndTime() throws {
        let calendar = summaryCalendar()
        let now = summaryDate(day: 17)
        let week = try #require(WeeklySummaryCalculator.weekInterval(containing: now, calendar: calendar))
        #expect(WeeklySummaryCalculator.weekKey(for: week, calendar: calendar) == "2026-06-14")

        let weekly = WeeklySummarySettings(weekday: 2, minutes: 9 * 60) // Monday 9:00
        let scheduled = try #require(
            WeeklySummaryCalculator.scheduledDate(for: weekly, inWeek: week, calendar: calendar)
        )
        #expect(scheduled == summaryDate(day: 15, hour: 9))
        #expect(now >= scheduled)

        let previous = try #require(
            WeeklySummaryCalculator.previousWeekInterval(before: week, calendar: calendar)
        )
        #expect(previous.start == summaryDate(day: 7, hour: 0))
        #expect(previous.end == summaryDate(day: 14, hour: 0))
    }

    @Test func sessionStorePersistsLastWeeklySummaryWeekKey() {
        let suite = "FlexbotTests.WeeklySummary.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.weeklySummaryTests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
        }

        #expect(store.loadLastWeeklySummaryWeekKey() == nil)
        store.saveLastWeeklySummaryWeekKey("2026-06-14")
        #expect(store.loadLastWeeklySummaryWeekKey() == "2026-06-14")
        store.saveLastWeeklySummaryWeekKey(nil)
        #expect(store.loadLastWeeklySummaryWeekKey() == nil)
    }
}
