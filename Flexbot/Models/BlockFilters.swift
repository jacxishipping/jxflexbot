//
//  BlockFilters.swift
//  Flexbot
//

import Foundation

struct BlockFilters: Codable, Equatable {
    var minPay: Double = 70
    var minDurationMinutes: Int = 180
    var startMinutes: Int = 6 * 60
    var endMinutes: Int = 22 * 60
    var warehouseIDs: Set<String> = Set(Warehouse.demoWarehouses.map(\.id))

    static let `default` = BlockFilters()

    var isAllDay: Bool {
        (startMinutes <= 0 && endMinutes >= 1439) || startMinutes == endMinutes
    }

    var allowsOvernightWindow: Bool {
        startMinutes > endMinutes && !isAllDay
    }

    var minPayText: String {
        FlexFormatters.money(minPay)
    }

    var durationText: String {
        FlexFormatters.duration(minutes: minDurationMinutes)
    }

    var timeWindowText: String {
        if isAllDay {
            return "Any time"
        }
        if allowsOvernightWindow {
            return "\(FlexFormatters.clockTime(minutes: startMinutes)) – \(FlexFormatters.clockTime(minutes: endMinutes)) next day"
        }
        return "\(FlexFormatters.clockTime(minutes: startMinutes)) – \(FlexFormatters.clockTime(minutes: endMinutes))"
    }

    var apiStartTime: String {
        FlexFormatters.apiTime(minutes: startMinutes)
    }

    var apiEndTime: String {
        FlexFormatters.apiTime(minutes: endMinutes)
    }

    /// Whether a block that starts at `date` falls inside the configured start-time window.
    func allowsStart(_ date: Date, calendar: Calendar = .current) -> Bool {
        if isAllDay {
            return true
        }
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)

        if allowsOvernightWindow {
            return minuteOfDay >= startMinutes || minuteOfDay <= endMinutes
        }
        return minuteOfDay >= startMinutes && minuteOfDay <= endMinutes
    }

    /// Keeps the selection valid when the available warehouse list changes.
    func normalised(for warehouses: [Warehouse]) -> BlockFilters {
        var copy = self
        let valid = Set(warehouses.map(\.id))

        guard !valid.isEmpty else {
            copy.warehouseIDs = []
            return copy
        }

        let overlap = warehouseIDs.intersection(valid)
        copy.warehouseIDs = overlap.isEmpty ? valid : overlap
        return copy
    }

    func clamped() -> BlockFilters {
        var copy = self
        copy.minPay = min(max(minPay, 0), 500)
        copy.minDurationMinutes = min(max(minDurationMinutes, 60), 480)
        copy.startMinutes = min(max(startMinutes, 0), 1439)
        copy.endMinutes = min(max(endMinutes, 0), 1439)
        return copy
    }
}

enum MatchResult: Equatable {
    case matched
    case skipped(String)

    var isMatch: Bool {
        if case .matched = self { return true }
        return false
    }

    var reason: String {
        switch self {
        case .matched: "Meets every filter"
        case .skipped(let reason): reason
        }
    }
}

enum BlockMatcher {
    /// Pure filter evaluation. Every rule must pass before a block can be accepted.
    static func evaluate(_ offer: BlockOffer, filters: BlockFilters, calendar: Calendar = .current) -> MatchResult {
        if !filters.warehouseIDs.isEmpty && !filters.warehouseIDs.contains(offer.warehouseId) {
            return .skipped("Warehouse not selected")
        }

        if offer.pay + 0.005 < filters.minPay {
            return .skipped("Below \(FlexFormatters.money(filters.minPay, currencyCode: offer.currencyCode)) minimum")
        }

        if filters.minDurationMinutes > 0 && offer.durationMinutes < filters.minDurationMinutes {
            return .skipped("Shorter than \(FlexFormatters.duration(minutes: filters.minDurationMinutes))")
        }

        if !filters.allowsStart(offer.startTime, calendar: calendar) {
            return .skipped("Starts outside your time window")
        }

        return .matched
    }
}
