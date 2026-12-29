//
//  WarehouseInsightsTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

private func insightsCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    calendar.firstWeekday = 1
    return calendar
}

private func insightsDate(day: Int, hour: Int = 10) -> Date {
    var components = DateComponents()
    components.year = 2026
    components.month = 6
    components.day = day
    components.hour = hour
    components.timeZone = TimeZone(secondsFromGMT: 0)
    return insightsCalendar().date(from: components)!
}

private func insightsOffer(
    id: String,
    warehouseId: String,
    warehouseName: String,
    pay: Double,
    durationMinutes: Int
) -> BlockOffer {
    let start = insightsDate(day: 17, hour: 12)
    return BlockOffer(
        offerId: id,
        warehouseId: warehouseId,
        warehouseName: warehouseName,
        locationDetail: nil,
        pay: pay,
        currencyCode: "USD",
        startTime: start,
        endTime: start.addingTimeInterval(Double(durationMinutes) * 60),
        isSurge: false,
        receivedAt: start,
        source: .live
    )
}

private func insightsRecord(
    offer: BlockOffer,
    outcome: OfferOutcome,
    timestamp: Date,
    reason: String = "Test"
) -> ActivityRecord {
    ActivityRecord(
        id: ActivityRecord.deviceID(offerId: offer.offerId),
        offer: offer,
        outcome: outcome,
        reason: reason,
        timestamp: timestamp
    )
}

@Suite("Warehouse insights")
struct WarehouseInsightsTests {
    @Test func periodIntervalsAndDayCounts() {
        let calendar = insightsCalendar()
        let now = insightsDate(day: 17, hour: 12) // Wednesday June 17, 2026

        let today = InsightsPeriod.today.interval(now: now, calendar: calendar)
        #expect(today.start == insightsDate(day: 17, hour: 0))
        #expect(InsightsPeriod.today.days(now: now, calendar: calendar).count == 1)

        let week = InsightsPeriod.thisWeek.interval(now: now, calendar: calendar)
        #expect(week.start == insightsDate(day: 14, hour: 0)) // Sunday with firstWeekday = 1
        #expect(InsightsPeriod.thisWeek.days(now: now, calendar: calendar).count == 4)

        let month = InsightsPeriod.last30Days.interval(now: now, calendar: calendar)
        #expect(month.start == insightsDate(day: 19, hour: 0)) // May 19
        #expect(InsightsPeriod.last30Days.days(now: now, calendar: calendar).count == 30)
    }

    @Test func aggregatesWarehousesAndRanksByEstimatedEarnings() throws {
        let calendar = insightsCalendar()
        let now = insightsDate(day: 17, hour: 18)

        let acceptedA = insightsOffer(
            id: "a-accepted",
            warehouseId: "dlv2",
            warehouseName: "DLV2 · North Valley Station",
            pay: 100,
            durationMinutes: 240
        )
        let skippedA = insightsOffer(
            id: "a-skipped",
            warehouseId: "dlv2",
            warehouseName: "DLV2 · North Valley Station",
            pay: 60,
            durationMinutes: 180
        )
        let acceptedB = insightsOffer(
            id: "b-accepted",
            warehouseId: "vnv2",
            warehouseName: "VNV2 · Same-Day Station",
            pay: 150,
            durationMinutes: 180
        )
        let skippedC = insightsOffer(
            id: "c-skipped",
            warehouseId: "c116",
            warehouseName: "C116 · Whole Foods",
            pay: 40,
            durationMinutes: 60
        )

        let records = [
            insightsRecord(offer: acceptedA, outcome: .accepted, timestamp: insightsDate(day: 17, hour: 9)),
            insightsRecord(offer: skippedA, outcome: .skipped, timestamp: insightsDate(day: 17, hour: 10)),
            insightsRecord(offer: acceptedB, outcome: .accepted, timestamp: insightsDate(day: 16, hour: 9)),
            insightsRecord(offer: skippedC, outcome: .skipped, timestamp: insightsDate(day: 17, hour: 11))
        ]

        let today = WarehouseInsightsCalculator.insights(
            records: records,
            period: .today,
            now: now,
            calendar: calendar
        )
        #expect(today.map(\.warehouseId) == ["dlv2", "c116"])
        let dlv2 = try #require(today.first)
        #expect(dlv2.blocksSeen == 2)
        #expect(dlv2.blocksAccepted == 1)
        #expect(dlv2.estimatedEarnings == 100)
        #expect(dlv2.averageHourlyRate == 25)
        #expect(dlv2.dailyActivity.count == 1)
        #expect(dlv2.dailyActivity.first?.count == 2)

        let c116 = try #require(today.last)
        #expect(c116.blocksSeen == 1)
        #expect(c116.blocksAccepted == 0)
        #expect(c116.estimatedEarnings == 0)
        #expect(c116.averageHourlyRate == 0)

        let last30 = WarehouseInsightsCalculator.insights(
            records: records,
            period: .last30Days,
            now: now,
            calendar: calendar
        )
        #expect(last30.map(\.warehouseId) == ["vnv2", "dlv2", "c116"])
        let vnv2 = try #require(last30.first)
        #expect(vnv2.estimatedEarnings == 150)
        #expect(vnv2.averageHourlyRate == 50)
        #expect(vnv2.dailyActivity.count == 30)
        #expect(vnv2.dailyActivity.reduce(0) { $0 + $1.count } == 1)
    }

    @Test func recentBlocksRespectPeriodSortingAndLimit() {
        let calendar = insightsCalendar()
        let now = insightsDate(day: 17, hour: 18)

        let records = (0..<12).map { index -> ActivityRecord in
            let offer = insightsOffer(
                id: "offer-\(index)",
                warehouseId: "dlv2",
                warehouseName: "DLV2 · North Valley Station",
                pay: 90 + Double(index),
                durationMinutes: 180
            )
            return insightsRecord(
                offer: offer,
                outcome: index.isMultiple(of: 2) ? .accepted : .skipped,
                timestamp: insightsDate(day: 17, hour: min(23, 1 + index))
            )
        }
        let oldRecord = insightsRecord(
            offer: insightsOffer(
                id: "old",
                warehouseId: "dlv2",
                warehouseName: "DLV2 · North Valley Station",
                pay: 80,
                durationMinutes: 180
            ),
            outcome: .accepted,
            timestamp: insightsDate(day: 1, hour: 9)
        )

        let recent = WarehouseInsightsCalculator.recentBlocks(
            warehouseId: "dlv2",
            records: records + [oldRecord],
            period: .today,
            now: now,
            calendar: calendar
        )
        #expect(recent.count == 10)
        #expect(recent.allSatisfy { $0.offer.offerId != "old" })
        #expect(recent.first?.offer.offerId == "offer-11")
        #expect(recent.map(\.timestamp) == recent.map(\.timestamp).sorted(by: >))

        let empty = WarehouseInsightsCalculator.insights(
            records: [],
            period: .last30Days,
            now: now,
            calendar: calendar
        )
        #expect(empty.isEmpty)
    }
}
