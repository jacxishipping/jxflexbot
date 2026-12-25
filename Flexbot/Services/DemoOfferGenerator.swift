//
//  DemoOfferGenerator.swift
//  Flexbot
//
//  Curated simulated offers so the full hunting flow can be tried without an Amazon account.
//

import Foundation

struct DemoOfferGenerator {
    private var scanIndex = 0
    private var offerCounter = 0
    private let calendar: Calendar

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    mutating func reset() {
        scanIndex = 0
        offerCounter = 0
    }

    /// Returns offers for the next scan. The first scan shows near misses, the next brings a match.
    mutating func nextOffers(
        filters: BlockFilters,
        warehouses: [Warehouse],
        now: Date = Date()
    ) -> [BlockOffer] {
        let activeWarehouses = warehouses.isEmpty ? Warehouse.demoWarehouses : warehouses
        let normalised = filters.normalised(for: activeWarehouses)
        let selectedWarehouses = activeWarehouses.filter { normalised.warehouseIDs.contains($0.id) }
        let validSelected = selectedWarehouses.isEmpty ? activeWarehouses : selectedWarehouses

        let misses = nearMissOffers(
            filters: normalised,
            allWarehouses: activeWarehouses,
            selectedWarehouses: validSelected,
            now: now
        )

        let currentScan = scanIndex
        scanIndex += 1

        switch currentScan {
        case 0:
            let curated = Array(misses.prefix(2))
            return curated.isEmpty
                ? [matchingOffer(filters: normalised, selectedWarehouses: validSelected, now: now)]
                : curated

        case 1:
            return [matchingOffer(filters: normalised, selectedWarehouses: validSelected, now: now)]

        default:
            return [matchingOffer(filters: normalised, selectedWarehouses: validSelected, now: now)]
        }
    }

    // MARK: - Offer construction

    private mutating func matchingOffer(
        filters: BlockFilters,
        selectedWarehouses: [Warehouse],
        now: Date
    ) -> BlockOffer {
        let warehouse = selectedWarehouses.first ?? Warehouse.demoWarehouses[0]
        let start = nextAllowedStart(filters: filters, now: now) ?? now.addingTimeInterval(60 * 60)
        let duration = max(filters.minDurationMinutes, 60)
        let pay = max(filters.minPay, 92)
        return makeOffer(
            pay: pay,
            durationMinutes: duration,
            start: start,
            warehouse: warehouse,
            isSurge: pay > 88,
            now: now
        )
    }

    private mutating func nearMissOffers(
        filters: BlockFilters,
        allWarehouses: [Warehouse],
        selectedWarehouses: [Warehouse],
        now: Date
    ) -> [BlockOffer] {
        let warehouse = selectedWarehouses.first ?? allWarehouses.first ?? Warehouse.demoWarehouses[0]
        let matchingStart = nextAllowedStart(filters: filters, now: now) ?? now.addingTimeInterval(60 * 45)
        var offers: [BlockOffer] = []

        // Below the minimum block pay.
        if filters.minPay > 0 {
            let pay = max(1, filters.minPay - 12)
            let duration = max(filters.minDurationMinutes, 60)
            offers.append(makeOffer(
                pay: pay,
                durationMinutes: duration,
                start: matchingStart,
                warehouse: warehouse,
                now: now
            ))
        }

        // Shorter than the minimum block length.
        if filters.minDurationMinutes > 60 {
            let duration = max(60, filters.minDurationMinutes - 60)
            let pay = max(filters.minPay, 84)
            offers.append(makeOffer(
                pay: pay,
                durationMinutes: duration,
                start: matchingStart,
                warehouse: warehouse,
                now: now
            ))
        }

        // A warehouse that is currently switched off.
        if let unselected = allWarehouses.first(where: { !filters.warehouseIDs.contains($0.id) }) {
            let pay = max(filters.minPay, 84)
            let duration = max(filters.minDurationMinutes, 60)
            offers.append(makeOffer(
                pay: pay,
                durationMinutes: duration,
                start: matchingStart,
                warehouse: unselected,
                now: now
            ))
        }

        // Starts outside the selected time window.
        if !filters.isAllDay, let outsideStart = outsideWindowStart(filters: filters, now: now) {
            let pay = max(filters.minPay, 84)
            let duration = max(filters.minDurationMinutes, 60)
            offers.append(makeOffer(
                pay: pay,
                durationMinutes: duration,
                start: outsideStart,
                warehouse: warehouse,
                now: now
            ))
        }

        return offers
    }

    private mutating func makeOffer(
        pay: Double,
        durationMinutes: Int,
        start: Date,
        warehouse: Warehouse,
        isSurge: Bool = false,
        now: Date
    ) -> BlockOffer {
        offerCounter += 1
        let identifier = "demo-\(offerCounter)-\(Int(now.timeIntervalSince1970))"
        return BlockOffer(
            offerId: identifier,
            warehouseId: warehouse.id,
            warehouseName: warehouse.name,
            locationDetail: nil,
            pay: pay,
            currencyCode: "USD",
            startTime: start,
            endTime: start.addingTimeInterval(Double(max(durationMinutes, 1)) * 60),
            isSurge: isSurge,
            receivedAt: now,
            source: .demo
        )
    }

    // MARK: - Time helpers

    private func allowedIntervals(for filters: BlockFilters) -> [(lower: Int, upper: Int)] {
        if filters.isAllDay {
            return [(0, 1439)]
        }
        if filters.startMinutes <= filters.endMinutes {
            return [(filters.startMinutes, filters.endMinutes)]
        }
        return [(filters.startMinutes, 1439), (0, filters.endMinutes)]
    }

    private func nextAllowedStart(filters: BlockFilters, now: Date, minimumLeadMinutes: Int = 45) -> Date? {
        let earliest = now.addingTimeInterval(Double(minimumLeadMinutes) * 60)
        let roundedEarliest = ceilToFiveMinutes(earliest)
        let startOfToday = calendar.startOfDay(for: roundedEarliest)
        let intervals = allowedIntervals(for: filters)

        for dayOffset in 0...14 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday) else { continue }
            for interval in intervals {
                let windowStart = day.addingTimeInterval(Double(interval.lower) * 60)
                let windowEnd = day.addingTimeInterval(Double(interval.upper) * 60)
                let candidate = max(windowStart, roundedEarliest)
                if candidate <= windowEnd {
                    return candidate
                }
            }
        }
        return nil
    }

    private func outsideWindowStart(filters: BlockFilters, now: Date) -> Date? {
        guard !filters.isAllDay else { return nil }
        let start = now.addingTimeInterval(60 * 60)
        // One-minute steps are cheap here and cover even very narrow windows.
        for minute in 0..<(3 * 24 * 60) {
            let candidate = start.addingTimeInterval(Double(minute) * 60)
            if !filters.allowsStart(candidate, calendar: calendar) {
                return candidate
            }
        }
        return nil
    }

    private func ceilToFiveMinutes(_ date: Date) -> Date {
        let step: TimeInterval = 5 * 60
        let seconds = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: ceil(seconds / step) * step)
    }
}
