//
//  FlexbotTests.swift
//  FlexbotTests
//

import Foundation
import Testing
@testable import Flexbot

private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    return calendar
}

private func testDate(hour: Int, minute: Int = 0, day: Int = 15, calendar: Calendar = utcCalendar()) -> Date {
    var components = DateComponents()
    components.year = 2026
    components.month = 6
    components.day = day
    components.hour = hour
    components.minute = minute
    components.second = 0
    components.timeZone = calendar.timeZone
    return calendar.date(from: components)!
}

private func testOffer(
    pay: Double = 90,
    start: Date = testDate(hour: 9),
    durationMinutes: Int = 180,
    warehouseID: String = "demo-vnv2",
    warehouseName: String = "VNV2 · Same-Day Station"
) -> BlockOffer {
    BlockOffer(
        offerId: "offer-\(UUID().uuidString)",
        warehouseId: warehouseID,
        warehouseName: warehouseName,
        locationDetail: nil,
        pay: pay,
        currencyCode: "USD",
        startTime: start,
        endTime: start.addingTimeInterval(Double(durationMinutes) * 60),
        isSurge: false,
        receivedAt: testDate(hour: 8),
        source: .demo
    )
}

@Suite("Block filters")
struct BlockFiltersTests {
    @Test func sameDayWindowMatchesOnlyInsideHours() {
        var filters = BlockFilters.default
        filters.startMinutes = 6 * 60
        filters.endMinutes = 22 * 60
        let calendar = utcCalendar()

        #expect(filters.allowsStart(testDate(hour: 6), calendar: calendar))
        #expect(filters.allowsStart(testDate(hour: 12), calendar: calendar))
        #expect(filters.allowsStart(testDate(hour: 22), calendar: calendar))
        #expect(!filters.allowsStart(testDate(hour: 5, minute: 59), calendar: calendar))
        #expect(!filters.allowsStart(testDate(hour: 22, minute: 1), calendar: calendar))
        #expect(!filters.isAllDay)
        #expect(!filters.allowsOvernightWindow)
    }

    @Test func overnightWindowMatchesBothSidesOfMidnight() {
        var filters = BlockFilters.default
        filters.startMinutes = 22 * 60
        filters.endMinutes = 6 * 60
        let calendar = utcCalendar()

        #expect(filters.allowsStart(testDate(hour: 23), calendar: calendar))
        #expect(filters.allowsStart(testDate(hour: 0), calendar: calendar))
        #expect(filters.allowsStart(testDate(hour: 6), calendar: calendar))
        #expect(!filters.allowsStart(testDate(hour: 12), calendar: calendar))
        #expect(filters.allowsOvernightWindow)
        #expect(!filters.isAllDay)
    }

    @Test func matchingStartAndEndMeansAnyTime() {
        var filters = BlockFilters.default
        filters.startMinutes = 10 * 60
        filters.endMinutes = 10 * 60
        let calendar = utcCalendar()

        #expect(filters.isAllDay)
        #expect(filters.allowsStart(testDate(hour: 3), calendar: calendar))
        #expect(filters.allowsStart(testDate(hour: 17), calendar: calendar))
    }

    @Test func apiTimeUsesTwentyFourHourFormat() {
        var filters = BlockFilters.default
        filters.startMinutes = 6 * 60
        filters.endMinutes = 22 * 60 + 30

        #expect(filters.apiStartTime == "06:00")
        #expect(filters.apiEndTime == "22:30")
    }

    @Test func warehouseSelectionKeepsOnlyValidOverlap() {
        let warehouses = Warehouse.demoWarehouses
        var filters = BlockFilters.default
        filters.warehouseIDs = ["demo-vnv2", "missing-id"]

        let normalised = filters.normalised(for: warehouses)
        #expect(normalised.warehouseIDs == ["demo-vnv2"])

        filters.warehouseIDs = ["missing-id"]
        let allSelected = filters.normalised(for: warehouses)
        #expect(allSelected.warehouseIDs == Set(warehouses.map(\.id)))
    }

    @Test func warehouseSelectionFallsBackToAllWhenNoneValid() {
        let warehouses = Warehouse.demoWarehouses
        var filters = BlockFilters.default
        filters.warehouseIDs = []

        let normalised = filters.normalised(for: warehouses)
        #expect(normalised.warehouseIDs == Set(warehouses.map(\.id)))
    }
}

@Suite("Block matcher")
struct BlockMatcherTests {
    @Test func offerPassingEveryRuleMatches() {
        let filters = BlockFilters.default
        let offer = testOffer(pay: 90, start: testDate(hour: 9), durationMinutes: 180)

        #expect(BlockMatcher.evaluate(offer, filters: filters, calendar: utcCalendar()) == .matched)
    }

    @Test func lowPayIsSkippedWithReason() {
        var filters = BlockFilters.default
        filters.minPay = 70
        let offer = testOffer(pay: 58, start: testDate(hour: 9), durationMinutes: 180)

        #expect(
            BlockMatcher.evaluate(offer, filters: filters, calendar: utcCalendar())
                == .skipped("Below $70 minimum")
        )
    }

    @Test func shortBlockIsSkippedWithReason() {
        var filters = BlockFilters.default
        filters.minDurationMinutes = 180
        let offer = testOffer(pay: 90, start: testDate(hour: 9), durationMinutes: 120)

        #expect(
            BlockMatcher.evaluate(offer, filters: filters, calendar: utcCalendar())
                == .skipped("Shorter than 3h")
        )
    }

    @Test func startOutsideWindowIsSkipped() {
        var filters = BlockFilters.default
        filters.startMinutes = 6 * 60
        filters.endMinutes = 22 * 60
        let offer = testOffer(pay: 90, start: testDate(hour: 23), durationMinutes: 180)

        #expect(
            BlockMatcher.evaluate(offer, filters: filters, calendar: utcCalendar())
                == .skipped("Starts outside your time window")
        )
    }

    @Test func unselectedWarehouseIsSkippedBeforeOtherRules() {
        let filters = BlockFilters.default
        let offer = testOffer(
            pay: 1,
            start: testDate(hour: 23),
            durationMinutes: 30,
            warehouseID: "another-warehouse"
        )

        #expect(
            BlockMatcher.evaluate(offer, filters: filters, calendar: utcCalendar())
                == .skipped("Warehouse not selected")
        )
    }

    @Test func payIsComparedAgainstTotalBlockPay() {
        var filters = BlockFilters.default
        filters.minPay = 100
        let offer = testOffer(pay: 100, start: testDate(hour: 9), durationMinutes: 300)

        #expect(BlockMatcher.evaluate(offer, filters: filters, calendar: utcCalendar()) == .matched)
    }
}

@Suite("Session store")
struct SessionStoreTests {
    private func makeStore() -> (store: SessionStore, defaults: UserDefaults, suite: String) {
        let suite = "FlexbotTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let service = "com.organizationName.Flexbot.tests.\(UUID().uuidString)"
        return (SessionStore(defaults: defaults, keychainService: service), defaults, suite)
    }

    @Test func filtersRoundTrip() {
        let (store, defaults, suite) = makeStore()
        defer {
            defaults.removePersistentDomain(forName: suite)
            store.clearSession()
        }

        var filters = BlockFilters.default
        filters.minPay = 115
        filters.minDurationMinutes = 240
        filters.startMinutes = 30
        filters.endMinutes = 12 * 60
        filters.warehouseIDs = ["demo-vnv2"]

        store.saveFilters(filters)
        #expect(store.loadFilters() == filters)
    }

    @Test func acceptedBlocksRoundTrip() {
        let (store, defaults, suite) = makeStore()
        defer {
            defaults.removePersistentDomain(forName: suite)
            store.clearSession()
        }

        let block = AcceptedBlock(
            offer: testOffer(),
            acceptedAt: testDate(hour: 8, minute: 30)
        )
        store.saveAcceptedBlocks([block])

        let loaded = store.loadAcceptedBlocks()
        #expect(loaded.count == 1)
        #expect(loaded.first?.id == block.id)
        #expect(loaded.first?.offer.pay == 90)
        #expect(loaded.first?.offer.warehouseName == "VNV2 · Same-Day Station")
    }

    @Test func demoModePreservesFalse() {
        let (store, defaults, suite) = makeStore()
        defer {
            defaults.removePersistentDomain(forName: suite)
            store.clearSession()
        }

        #expect(store.loadDemoMode() == nil)
        store.saveDemoMode(false)
        #expect(store.loadDemoMode() == false)
        store.saveDemoMode(true)
        #expect(store.loadDemoMode() == true)
    }

    @Test func sessionIsSavedAndCleared() {
        let (store, defaults, suite) = makeStore()
        defer {
            defaults.removePersistentDomain(forName: suite)
            store.clearSession()
        }

        let session = AccountSession(
            refreshToken: "refresh-token",
            accessToken: "access-token",
            cookieHeader: "session-id=abc",
            instanceId: "instance-id",
            connectedAt: testDate(hour: 8)
        )

        #expect(store.saveSession(session))
        #expect(store.loadSession() == session)

        var refreshed = session
        refreshed.accessToken = "refreshed-access-token"
        #expect(store.saveSession(refreshed))
        #expect(store.loadSession() == refreshed)

        store.clearSession()
        #expect(store.loadSession() == nil)
    }

    @Test func captchaSettingsAndStatsRoundTrip() {
        let (store, defaults, suite) = makeStore()
        defer {
            defaults.removePersistentDomain(forName: suite)
            store.clearSession()
        }

        #expect(store.loadCaptchaSolverBaseURL() == nil)
        store.saveCaptchaSolverBaseURL("https://solver.example.com")
        #expect(store.loadCaptchaSolverBaseURL() == "https://solver.example.com")

        var stats = CaptchaSolverStats()
        stats.attempts = 4
        stats.failures = 1
        stats.successes = 3
        stats.lastFailureAt = testDate(hour: 8, minute: 15)
        stats.lastFailureMessage = "Solver timed out"
        stats.lastSolveDuration = 6.5

        store.saveCaptchaStats(stats)
        #expect(store.loadCaptchaStats() == stats)
    }
}

@Suite("Flexbot lifecycle")
struct FlexbotLifecycleTests {
    @MainActor
    @Test func movingToBackgroundPausesDemoHunt() {
        let suite = "FlexbotTests.Lifecycle.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = SessionStore(
            defaults: defaults,
            keychainService: "com.organizationName.Flexbot.tests.\(UUID().uuidString)"
        )
        defer {
            defaults.removePersistentDomain(forName: suite)
            store.clearSession()
        }

        let model = FlexbotModel(store: store)
        model.setAppActive(true)
        model.startScanning()
        #expect(model.isScanning)

        model.setAppActive(false)
        #expect(!model.isScanning)
        #expect(model.isHuntingPaused)
        #expect(model.scanError?.contains("background") == true)
        model.stopScanning()
    }
}
