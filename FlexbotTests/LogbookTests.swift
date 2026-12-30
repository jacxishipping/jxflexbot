//
//  LogbookTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

private func logbookCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    calendar.firstWeekday = 1
    return calendar
}

private func logbookDate(day: Int, hour: Int = 10) -> Date {
    var components = DateComponents()
    components.year = 2026
    components.month = 6
    components.day = day
    components.hour = hour
    components.timeZone = TimeZone(secondsFromGMT: 0)
    return logbookCalendar().date(from: components)!
}

private func logbookOffer(id: String, day: Int, pay: Double, durationMinutes: Int = 240) -> BlockOffer {
    let start = logbookDate(day: day, hour: 10)
    return BlockOffer(
        offerId: id,
        warehouseId: "dlv2",
        warehouseName: "DLV2 · North Valley Station",
        locationDetail: nil,
        pay: pay,
        currencyCode: "USD",
        startTime: start,
        endTime: start.addingTimeInterval(Double(durationMinutes) * 60),
        isSurge: false,
        receivedAt: start.addingTimeInterval(-3600),
        source: .live
    )
}

@Suite("Logbook")
struct LogbookTests {
    @Test func mergesAcceptedBlocksAndGroupsByWeek() {
        let calendar = logbookCalendar()
        let offer1 = logbookOffer(id: "offer-1", day: 15, pay: 100)
        let offer2 = logbookOffer(id: "offer-2", day: 16, pay: 120)
        let offer3 = logbookOffer(id: "offer-3", day: 23, pay: 80)

        let activityRecord = ActivityRecord(
            id: ActivityRecord.deviceID(offerId: "offer-1"),
            offer: offer1,
            outcome: .accepted,
            reason: "Accepted automatically",
            timestamp: logbookDate(day: 14, hour: 9)
        )

        let blocks = LogbookCalculator.acceptedBlocks(
            activityRecords: [activityRecord],
            acceptedBlocks: [
                AcceptedBlock(offer: offer1, acceptedAt: logbookDate(day: 14, hour: 9)),
                AcceptedBlock(offer: offer2, acceptedAt: logbookDate(day: 15, hour: 9)),
                AcceptedBlock(offer: offer3, acceptedAt: logbookDate(day: 22, hour: 9))
            ]
        )
        #expect(blocks.count == 3)
        #expect(Set(blocks.map(\.id)) == ["offer-1", "offer-2", "offer-3"])

        let weekBlocks = LogbookCalculator.blocks(
            inWeekContaining: logbookDate(day: 17),
            from: blocks,
            calendar: calendar
        )
        #expect(weekBlocks.map(\.id) == ["offer-1", "offer-2"])

        let nextWeekBlocks = LogbookCalculator.blocks(
            inWeekContaining: logbookDate(day: 24),
            from: blocks,
            calendar: calendar
        )
        #expect(nextWeekBlocks.map(\.id) == ["offer-3"])
    }

    @Test func summaryAndNetEarningsSubtractExpenses() {
        let offer1 = logbookOffer(id: "offer-1", day: 15, pay: 100)
        let offer2 = logbookOffer(id: "offer-2", day: 16, pay: 120)
        let blocks = [
            LogbookBlock(offer: offer1, acceptedAt: logbookDate(day: 14)),
            LogbookBlock(offer: offer2, acceptedAt: logbookDate(day: 15))
        ]
        let entries: [String: BlockLogEntry] = [
            "offer-1": BlockLogEntry(offerId: "offer-1", miles: 20.5, expenses: 15)
        ]

        let summary = LogbookCalculator.summary(for: blocks, entries: entries)
        #expect(summary.miles == 20.5)
        #expect(summary.expenses == 15)
        #expect(summary.netEarnings == 205)

        #expect(LogbookCalculator.netEarnings(for: offer1, entry: entries["offer-1"]) == 85)
        #expect(LogbookCalculator.netEarnings(for: offer2, entry: nil) == 120)
        #expect(
            LogbookCalculator.netEarnings(
                for: offer1,
                entry: BlockLogEntry(offerId: "offer-1", miles: 0, expenses: 130)
            ) == -30
        )
    }

    @Test func sessionStorePersistsLogbookEntries() {
        let suite = "FlexbotTests.Logbook.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.logbookTests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
        }

        #expect(store.loadBlockLogEntries().isEmpty)
        let entries = [
            "offer-1": BlockLogEntry(offerId: "offer-1", miles: 12.5, expenses: 18.25)
        ]
        store.saveBlockLogEntries(entries)
        #expect(store.loadBlockLogEntries() == entries)
    }

    @Test @MainActor
    func modelRoundsAndClearsLogEntries() {
        let suite = "FlexbotTests.LogbookModel.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.logbookModelTests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
            store.clearSession()
        }

        let model = FlexbotModel(store: store)
        #expect(model.blockLogEntry(for: "offer-1") == nil)

        model.saveBlockLogEntry(offerId: "offer-1", miles: 12.344, expenses: 18.256)
        let saved = model.blockLogEntry(for: "offer-1")
        #expect(saved?.offerId == "offer-1")
        #expect(abs((saved?.miles ?? 0) - 12.34) < 0.001)
        #expect(abs((saved?.expenses ?? 0) - 18.26) < 0.001)

        model.saveBlockLogEntry(offerId: "offer-1", miles: 0, expenses: 0)
        #expect(model.blockLogEntry(for: "offer-1") == nil)

        model.saveBlockLogEntry(offerId: "offer-2", miles: 5, expenses: 10)
        model.clearBlockLogEntry(offerId: "offer-2")
        #expect(model.blockLogEntry(for: "offer-2") == nil)
    }
}
