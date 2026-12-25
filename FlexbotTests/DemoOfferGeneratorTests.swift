//
//  DemoOfferGeneratorTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

@Suite("Demo offer generator")
struct DemoOfferGeneratorTests {
    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    private static var fixedNow: Date {
        var components = DateComponents()
        components.year = 2026
        components.month = 6
        components.day = 15
        components.hour = 8
        components.minute = 0
        components.timeZone = utcCalendar.timeZone
        return utcCalendar.date(from: components)!
    }

    @Test func firstScanShowsNearMissesThenSecondScanMatches() {
        var generator = DemoOfferGenerator(calendar: Self.utcCalendar)
        let filters = BlockFilters.default
        let warehouses = Warehouse.demoWarehouses

        let firstScan = generator.nextOffers(filters: filters, warehouses: warehouses, now: Self.fixedNow)
        #expect(firstScan.count == 2)

        for offer in firstScan {
            let result = BlockMatcher.evaluate(offer, filters: filters, calendar: Self.utcCalendar)
            #expect(!result.isMatch)
            if case .skipped(let reason) = result {
                #expect(!reason.isEmpty)
            }
        }

        let secondScan = generator.nextOffers(filters: filters, warehouses: warehouses, now: Self.fixedNow)
        #expect(secondScan.count == 1)

        let match = secondScan[0]
        #expect(BlockMatcher.evaluate(match, filters: filters, calendar: Self.utcCalendar) == .matched)
        #expect(filters.warehouseIDs.contains(match.warehouseId))
        #expect(match.pay >= filters.minPay)
        #expect(match.durationMinutes >= filters.minDurationMinutes)
        #expect(filters.allowsStart(match.startTime, calendar: Self.utcCalendar))
        #expect(match.startTime > Self.fixedNow)
    }

    @Test func resetStartsTheCuratedSequenceAgain() {
        var generator = DemoOfferGenerator(calendar: Self.utcCalendar)
        let filters = BlockFilters.default
        let warehouses = Warehouse.demoWarehouses

        _ = generator.nextOffers(filters: filters, warehouses: warehouses, now: Self.fixedNow)
        _ = generator.nextOffers(filters: filters, warehouses: warehouses, now: Self.fixedNow)
        generator.reset()

        let restarted = generator.nextOffers(filters: filters, warehouses: warehouses, now: Self.fixedNow)
        #expect(restarted.count == 2)
        #expect(restarted.allSatisfy { !BlockMatcher.evaluate($0, filters: filters, calendar: Self.utcCalendar).isMatch })
    }

    @Test func generatedMatchRespectsStrictFilters() {
        var generator = DemoOfferGenerator(calendar: Self.utcCalendar)
        var filters = BlockFilters.default
        filters.minPay = 150
        filters.minDurationMinutes = 240
        filters.startMinutes = 20 * 60
        filters.endMinutes = 2 * 60
        filters.warehouseIDs = ["demo-dlv4"]

        let firstScan = generator.nextOffers(filters: filters, warehouses: Warehouse.demoWarehouses, now: Self.fixedNow)
        #expect(firstScan.allSatisfy { !BlockMatcher.evaluate($0, filters: filters, calendar: Self.utcCalendar).isMatch })

        let secondScan = generator.nextOffers(filters: filters, warehouses: Warehouse.demoWarehouses, now: Self.fixedNow)
        let match = secondScan[0]
        #expect(BlockMatcher.evaluate(match, filters: filters, calendar: Self.utcCalendar) == .matched)
        #expect(match.warehouseId == "demo-dlv4")
        #expect(match.pay >= 150)
        #expect(match.durationMinutes >= 240)
    }

    @Test func permissiveFiltersProduceAnImmediateMatch() {
        var generator = DemoOfferGenerator(calendar: Self.utcCalendar)
        var filters = BlockFilters.default
        filters.minPay = 0
        filters.minDurationMinutes = 60
        filters.startMinutes = 0
        filters.endMinutes = 1439

        let firstScan = generator.nextOffers(filters: filters, warehouses: Warehouse.demoWarehouses, now: Self.fixedNow)
        #expect(firstScan.count == 1)
        #expect(BlockMatcher.evaluate(firstScan[0], filters: filters, calendar: Self.utcCalendar) == .matched)
    }

    @Test func generatedOfferIDsAreUniqueWithinASequence() {
        var generator = DemoOfferGenerator(calendar: Self.utcCalendar)
        let filters = BlockFilters.default

        var ids: [String] = []
        for _ in 0..<5 {
            let offers = generator.nextOffers(filters: filters, warehouses: Warehouse.demoWarehouses, now: Self.fixedNow)
            ids.append(contentsOf: offers.map(\.offerId))
        }

        #expect(Set(ids).count == ids.count)
    }
}
