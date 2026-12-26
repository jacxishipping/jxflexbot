//
//  ActivityTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

private func activityCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    calendar.firstWeekday = 1
    return calendar
}

private func activityDate(year: Int = 2026, month: Int = 6, day: Int, hour: Int = 9) -> Date {
    var components = DateComponents()
    components.year = year
    components.month = month
    components.day = day
    components.hour = hour
    components.timeZone = TimeZone(secondsFromGMT: 0)
    return activityCalendar().date(from: components)!
}

private func activityOffer(id: String = "offer-1", pay: Double = 92) -> BlockOffer {
    let start = activityDate(day: 18, hour: 10)
    return BlockOffer(
        offerId: id,
        warehouseId: "dlv2",
        warehouseName: "DLV2 · North Valley Station",
        locationDetail: nil,
        pay: pay,
        currencyCode: "USD",
        startTime: start,
        endTime: start.addingTimeInterval(4 * 60 * 60),
        isSurge: false,
        receivedAt: activityDate(day: 17),
        source: .live
    )
}

@Suite("Activity history")
struct ActivityTests {
    @Test func filtersByDateOutcomeAndSortsNewestFirst() {
        let calendar = activityCalendar()
        let now = activityDate(day: 17, hour: 12)
        let records = [
            ActivityRecord(
                id: ActivityRecord.deviceID(offerId: "a"),
                offer: activityOffer(id: "a"),
                outcome: .skipped,
                reason: "Below $70 minimum",
                timestamp: activityDate(day: 17, hour: 9)
            ),
            ActivityRecord(
                id: ActivityRecord.deviceID(offerId: "b"),
                offer: activityOffer(id: "b"),
                outcome: .accepted,
                reason: "Accepted automatically",
                timestamp: activityDate(day: 17, hour: 11)
            ),
            ActivityRecord(
                id: ActivityRecord.workerID(offerId: "c"),
                offer: activityOffer(id: "c"),
                outcome: .matched,
                reason: "Meets every filter",
                timestamp: activityDate(day: 16, hour: 11)
            ),
            ActivityRecord(
                id: ActivityRecord.workerID(offerId: "d"),
                offer: activityOffer(id: "d"),
                outcome: .failed,
                reason: "That block was no longer available.",
                timestamp: activityDate(day: 10, hour: 11)
            )
        ]

        let today = ActivityFilter.filter(records, date: .today, outcome: nil, now: now, calendar: calendar)
        #expect(today.map(\.offer.offerId) == ["b", "a"])

        let todaySkipped = ActivityFilter.filter(records, date: .today, outcome: .skipped, now: now, calendar: calendar)
        #expect(todaySkipped.map(\.offer.offerId) == ["a"])

        let yesterday = ActivityFilter.filter(records, date: .yesterday, outcome: nil, now: now, calendar: calendar)
        #expect(yesterday.map(\.offer.offerId) == ["c"])

        let last7 = ActivityFilter.filter(records, date: .last7Days, outcome: nil, now: now, calendar: calendar)
        #expect(last7.map(\.offer.offerId) == ["b", "a", "c"])

        let specific = ActivityFilter.filter(
            records,
            date: .specific(activityDate(day: 10)),
            outcome: nil,
            now: now,
            calendar: calendar
        )
        #expect(specific.map(\.offer.offerId) == ["d"])

        let allFailed = ActivityFilter.filter(records, date: .all, outcome: .failed, now: now, calendar: calendar)
        #expect(allFailed.map(\.offer.offerId) == ["d"])

        #expect(records[2].isFromWorker)
        #expect(!records[0].isFromWorker)
    }

    @Test func summaryAddsLocalAndWorkerStatsForTodayAndWeek() {
        let calendar = activityCalendar()
        let now = activityDate(day: 17, hour: 12) // Wednesday

        let todayKey = ActivitySummaryCalculator.dayKey(for: now, calendar: calendar)
        let mondayKey = ActivitySummaryCalculator.dayKey(for: activityDate(day: 15), calendar: calendar)
        let lastSaturdayKey = ActivitySummaryCalculator.dayKey(for: activityDate(day: 13), calendar: calendar)

        let localDays: [String: ActivityDayStats] = [
            todayKey: ActivityDayStats(scans: 10, offersSeen: 4, matches: 2, secured: 1, earnings: 92),
            mondayKey: ActivityDayStats(scans: 5, offersSeen: 1, matches: 1, secured: 0, earnings: 0),
            lastSaturdayKey: ActivityDayStats(scans: 99, offersSeen: 9, matches: 9, secured: 9, earnings: 900)
        ]
        let workerDays: [String: ActivityDayStats] = [
            todayKey: ActivityDayStats(scans: 20, offersSeen: 6, matches: 3, secured: 1, earnings: 115),
            mondayKey: ActivityDayStats(scans: 7, offersSeen: 2, matches: 1, secured: 1, earnings: 80)
        ]

        let today = ActivitySummaryCalculator.todaySummary(
            now: now,
            localDays: localDays,
            workerDays: workerDays,
            calendar: calendar
        )
        #expect(today.scans == 30)
        #expect(today.matches == 5)
        #expect(today.secured == 2)
        #expect(today.earnings == 207)

        let week = ActivitySummaryCalculator.weekSummary(
            now: now,
            localDays: localDays,
            workerDays: workerDays,
            calendar: calendar
        )
        #expect(week.scans == 42)
        #expect(week.matches == 7)
        #expect(week.secured == 3)
        #expect(week.earnings == 287)
    }

    @Test func dayStatsDecodeMissingFieldsAsZero() throws {
        let stats = try JSONDecoder().decode(ActivityDayStats.self, from: Data("{\"scans\":4}".utf8))
        #expect(stats.scans == 4)
        #expect(stats.offersSeen == 0)
        #expect(stats.matches == 0)
        #expect(stats.secured == 0)
        #expect(stats.earnings == 0)
    }

    @Test func sessionStorePersistsActivityRecordsAndDays() {
        let suite = "FlexbotTests.Activity.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.activityTests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
        }

        let record = ActivityRecord(
            id: ActivityRecord.deviceID(offerId: "offer-1"),
            offer: activityOffer(id: "offer-1"),
            outcome: .skipped,
            reason: "Below $70 minimum",
            timestamp: activityDate(day: 17, hour: 9)
        )
        store.saveActivityRecords([record])
        #expect(store.loadActivityRecords() == [record])

        let local: [String: ActivityDayStats] = [
            "2026-06-17": ActivityDayStats(scans: 12, offersSeen: 3, matches: 1, secured: 1, earnings: 92)
        ]
        let worker: [String: ActivityDayStats] = [
            "2026-06-17": ActivityDayStats(scans: 30, offersSeen: 5, matches: 2, secured: 0, earnings: 0)
        ]
        store.saveLocalActivityDays(local)
        store.saveWorkerActivityDays(worker)
        #expect(store.loadLocalActivityDays() == local)
        #expect(store.loadWorkerActivityDays() == worker)
    }

    @Test func weeklyGoalProgressCalculatesPercentageRemainingAndMetState() {
        let behind = WeeklyEarningsGoalProgress(goal: 500, earned: 220)
        #expect(behind.fraction == 0.44)
        #expect(behind.percentageReached == 44)
        #expect(behind.remaining == 280)
        #expect(!behind.isMet)

        let met = WeeklyEarningsGoalProgress(goal: 500, earned: 560)
        #expect(met.fraction == 1)
        #expect(met.percentageReached == 100)
        #expect(met.remaining == 0)
        #expect(met.isMet)

        let empty = WeeklyEarningsGoalProgress(goal: 500, earned: 0)
        #expect(empty.fraction == 0)
        #expect(empty.percentageReached == 0)
        #expect(empty.remaining == 500)
        #expect(!empty.isMet)
    }

    @Test func sessionStorePersistsWeeklyEarningsGoal() {
        let suite = "FlexbotTests.Goal.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.goalTests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
        }

        #expect(store.loadWeeklyEarningsGoal() == nil)
        store.saveWeeklyEarningsGoal(650.5)
        #expect(store.loadWeeklyEarningsGoal() == 650.5)
        store.saveWeeklyEarningsGoal(nil)
        #expect(store.loadWeeklyEarningsGoal() == nil)
    }

    @Test func csvExportUsesFilteredRecordsAndEscapesFields() throws {
        let calendar = activityCalendar()
        let now = activityDate(day: 17, hour: 12)
        let acceptedOffer = activityOffer(id: "offer-1", pay: 92)
        let skippedOffer = activityOffer(id: "offer-2", pay: 58)

        let records = [
            ActivityRecord(
                id: ActivityRecord.deviceID(offerId: "offer-1"),
                offer: acceptedOffer,
                outcome: .accepted,
                reason: "Accepted automatically",
                timestamp: activityDate(day: 17, hour: 11)
            ),
            ActivityRecord(
                id: ActivityRecord.workerID(offerId: "offer-2"),
                offer: skippedOffer,
                outcome: .skipped,
                reason: "Skipped, \"too cheap\"\ncheck again",
                timestamp: activityDate(day: 17, hour: 10)
            )
        ]

        let filtered = ActivityFilter.filter(
            records,
            date: .today,
            outcome: .accepted,
            now: now,
            calendar: calendar
        )
        let csv = ActivityCSVExporter.csv(records: filtered)
        let lines = csv.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(lines[0] == ActivityCSVExporter.header)
        #expect(csv.contains("Accepted"))
        #expect(csv.contains("92.00"))
        #expect(csv.contains("DLV2 · North Valley Station"))
        #expect(!csv.contains("Skipped"))
        #expect(!csv.contains("offer-2"))
        #expect(lines.filter { !$0.isEmpty }.count == 2)

        let allCSV = ActivityCSVExporter.csv(records: records)
        #expect(allCSV.contains("\"Skipped, \"\"too cheap\"\"\ncheck again\""))

        let fileURL = try ActivityCSVExporter.write(records: Array(records.prefix(1)))
        defer { try? FileManager.default.removeItem(at: fileURL) }
        #expect(fileURL.lastPathComponent.hasPrefix("flexbot-activity-"))
        #expect(fileURL.pathExtension == "csv")
        let contents = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(contents == ActivityCSVExporter.csv(records: Array(records.prefix(1))))
    }
}
