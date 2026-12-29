//
//  WarehouseInsightsModels.swift
//  Flexbot
//

import Foundation

enum InsightsPeriod: String, CaseIterable, Identifiable {
    case today
    case thisWeek
    case last30Days

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .thisWeek: "This week"
        case .last30Days: "Last 30 days"
        }
    }

    func interval(now: Date = Date(), calendar: Calendar = .current) -> DateInterval {
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        switch self {
        case .today:
            return DateInterval(start: todayStart, end: tomorrowStart)
        case .thisWeek:
            let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? todayStart
            return DateInterval(start: calendar.startOfDay(for: weekStart), end: tomorrowStart)
        case .last30Days:
            let start = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
            return DateInterval(start: start, end: tomorrowStart)
        }
    }

    func days(now: Date = Date(), calendar: Calendar = .current) -> [Date] {
        let todayStart = calendar.startOfDay(for: now)
        let start = calendar.startOfDay(for: interval(now: now, calendar: calendar).start)
        var result: [Date] = []
        var day = start
        while day <= todayStart {
            result.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }
}

struct WarehouseDayActivity: Identifiable, Equatable {
    let day: Date
    let count: Int

    var id: Date { day }
}

struct WarehouseInsight: Identifiable, Equatable {
    let warehouseId: String
    let warehouseName: String
    let blocksSeen: Int
    let blocksAccepted: Int
    let estimatedEarnings: Double
    let averageHourlyRate: Double
    let dailyActivity: [WarehouseDayActivity]

    var id: String { warehouseId }
}

enum WarehouseInsightsCalculator {
    static func insights(
        records: [ActivityRecord],
        period: InsightsPeriod,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [WarehouseInsight] {
        let interval = period.interval(now: now, calendar: calendar)
        let days = period.days(now: now, calendar: calendar)

        let relevant = records.filter { record in
            record.timestamp >= interval.start && record.timestamp < interval.end
        }
        let grouped = Dictionary(grouping: relevant) { $0.offer.warehouseId }

        let insights = grouped.map { warehouseId, warehouseRecords -> WarehouseInsight in
            let accepted = warehouseRecords.filter { $0.outcome == .accepted }
            let earnings = accepted.reduce(0) { $0 + $1.offer.pay }
            let acceptedHours = accepted.reduce(0) { $0 + Double($1.offer.durationMinutes) / 60 }
            let hourlyRate = acceptedHours > 0 ? earnings / acceptedHours : 0
            let warehouseName = warehouseRecords.last?.offer.warehouseName
                ?? warehouseRecords.first?.offer.warehouseName
                ?? "Warehouse \(warehouseId.prefix(6))"

            let dailyActivity = days.map { day -> WarehouseDayActivity in
                let start = calendar.startOfDay(for: day)
                let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
                let count = warehouseRecords.filter { record in
                    record.timestamp >= start && record.timestamp < end
                }.count
                return WarehouseDayActivity(day: start, count: count)
            }

            return WarehouseInsight(
                warehouseId: warehouseId,
                warehouseName: warehouseName,
                blocksSeen: warehouseRecords.count,
                blocksAccepted: accepted.count,
                estimatedEarnings: earnings,
                averageHourlyRate: hourlyRate,
                dailyActivity: dailyActivity
            )
        }

        return insights.sorted { lhs, rhs in
            if lhs.estimatedEarnings != rhs.estimatedEarnings {
                return lhs.estimatedEarnings > rhs.estimatedEarnings
            }
            if lhs.blocksAccepted != rhs.blocksAccepted {
                return lhs.blocksAccepted > rhs.blocksAccepted
            }
            if lhs.blocksSeen != rhs.blocksSeen {
                return lhs.blocksSeen > rhs.blocksSeen
            }
            return lhs.warehouseName.localizedCaseInsensitiveCompare(rhs.warehouseName) == .orderedAscending
        }
    }

    static func recentBlocks(
        warehouseId: String,
        records: [ActivityRecord],
        period: InsightsPeriod,
        now: Date = Date(),
        calendar: Calendar = .current,
        limit: Int = 10
    ) -> [ActivityRecord] {
        let interval = period.interval(now: now, calendar: calendar)
        return records
            .filter { record in
                record.offer.warehouseId == warehouseId
                    && record.timestamp >= interval.start
                    && record.timestamp < interval.end
            }
            .sorted { $0.timestamp > $1.timestamp }
            .prefix(limit)
            .map { $0 }
    }
}
