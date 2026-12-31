//
//  WeeklySummaryModels.swift
//  Flexbot
//

import Foundation

struct WeeklySummaryStats: Equatable {
    let scans: Int
    let blocksAccepted: Int
    let estimatedEarnings: Double
}

struct WeeklyTopWarehouse: Equatable {
    let name: String
    let earnings: Double
}

struct WeeklySummaryData: Equatable {
    let weekStart: Date
    let weekEnd: Date
    let thisWeek: WeeklySummaryStats
    let previousWeek: WeeklySummaryStats
    let goal: Double?
    let topWarehouse: WeeklyTopWarehouse?
}

enum WeeklySummaryCalculator {
    static func weekInterval(containing date: Date, calendar: Calendar = .current) -> DateInterval? {
        calendar.dateInterval(of: .weekOfYear, for: date)
    }

    static func previousWeekInterval(before interval: DateInterval, calendar: Calendar = .current) -> DateInterval? {
        guard let start = calendar.date(byAdding: .day, value: -7, to: interval.start) else {
            return nil
        }
        return DateInterval(start: start, end: interval.start)
    }

    static func scheduledDate(
        for weekly: WeeklySummarySettings,
        inWeek interval: DateInterval,
        calendar: Calendar = .current
    ) -> Date? {
        let weekStartWeekday = calendar.component(.weekday, from: interval.start)
        let configuredWeekday = WeeklySummaryWeekday.normalized(weekly.weekday)
        let dayOffset = (configuredWeekday - weekStartWeekday + 7) % 7
        guard let day = calendar.date(byAdding: .day, value: dayOffset, to: interval.start) else {
            return nil
        }
        let minutes = ((weekly.minutes % 1440) + 1440) % 1440
        return calendar.date(
            bySettingHour: minutes / 60,
            minute: minutes % 60,
            second: 0,
            of: day
        )
    }

    static func weekKey(for interval: DateInterval, calendar: Calendar = .current) -> String {
        ActivitySummaryCalculator.dayKey(for: interval.start, calendar: calendar)
    }

    static func stats(
        for interval: DateInterval,
        localDays: [String: ActivityDayStats],
        workerDays: [String: ActivityDayStats],
        calendar: Calendar = .current
    ) -> WeeklySummaryStats {
        let summary = ActivitySummaryCalculator.summary(
            from: interval.start,
            to: interval.end.addingTimeInterval(-1),
            localDays: localDays,
            workerDays: workerDays,
            calendar: calendar
        )
        return WeeklySummaryStats(
            scans: summary.scans,
            blocksAccepted: summary.secured,
            estimatedEarnings: summary.earnings
        )
    }

    static func topWarehouse(
        records: [ActivityRecord],
        in interval: DateInterval
    ) -> WeeklyTopWarehouse? {
        var totals: [String: WeeklyTopWarehouse] = [:]
        for record in records where record.outcome == .accepted {
            guard record.timestamp >= interval.start, record.timestamp < interval.end else {
                continue
            }
            let id = record.offer.warehouseId
            let existing = totals[id]
            totals[id] = WeeklyTopWarehouse(
                name: existing?.name ?? record.offer.warehouseName,
                earnings: (existing?.earnings ?? 0) + record.offer.pay
            )
        }
        guard let best = totals.values.max(by: { $0.earnings < $1.earnings }),
              best.earnings > 0 else {
            return nil
        }
        return best
    }

    static func data(
        now: Date = Date(),
        localDays: [String: ActivityDayStats],
        workerDays: [String: ActivityDayStats],
        goal: Double?,
        records: [ActivityRecord],
        calendar: Calendar = .current
    ) -> WeeklySummaryData? {
        guard let current = weekInterval(containing: now, calendar: calendar),
              let previous = previousWeekInterval(before: current, calendar: calendar) else {
            return nil
        }
        return WeeklySummaryData(
            weekStart: current.start,
            weekEnd: current.end,
            thisWeek: stats(
                for: current,
                localDays: localDays,
                workerDays: workerDays,
                calendar: calendar
            ),
            previousWeek: stats(
                for: previous,
                localDays: localDays,
                workerDays: workerDays,
                calendar: calendar
            ),
            goal: goal,
            topWarehouse: topWarehouse(records: records, in: current)
        )
    }
}
