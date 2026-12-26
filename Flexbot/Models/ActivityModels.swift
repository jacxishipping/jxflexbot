//
//  ActivityModels.swift
//  Flexbot
//

import Foundation

extension OfferOutcome {
    var activityLabel: String {
        switch self {
        case .accepted: "Accepted"
        case .matched: "Matched"
        case .skipped: "Skipped"
        case .failed: "Failed"
        }
    }

    var activityReasonTitle: String {
        switch self {
        case .accepted: "Accepted automatically"
        case .matched: "Why it matched"
        case .skipped: "Why it was skipped"
        case .failed: "Why accepting failed"
        }
    }
}

struct ActivityRecord: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var offer: BlockOffer
    var outcome: OfferOutcome
    var reason: String
    var timestamp: Date

    static func deviceID(offerId: String) -> String {
        "device-\(offerId)"
    }

    static func workerID(offerId: String) -> String {
        "worker-\(offerId)"
    }

    var isFromWorker: Bool {
        id.hasPrefix("worker-")
    }
}

struct ActivityDayStats: Codable, Equatable {
    var scans: Int = 0
    var offersSeen: Int = 0
    var matches: Int = 0
    var secured: Int = 0
    var earnings: Double = 0

    init(
        scans: Int = 0,
        offersSeen: Int = 0,
        matches: Int = 0,
        secured: Int = 0,
        earnings: Double = 0
    ) {
        self.scans = scans
        self.offersSeen = offersSeen
        self.matches = matches
        self.secured = secured
        self.earnings = earnings
    }

    enum CodingKeys: String, CodingKey {
        case scans
        case offersSeen
        case matches
        case secured
        case earnings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scans = try container.decodeIfPresent(Int.self, forKey: .scans) ?? 0
        offersSeen = try container.decodeIfPresent(Int.self, forKey: .offersSeen) ?? 0
        matches = try container.decodeIfPresent(Int.self, forKey: .matches) ?? 0
        secured = try container.decodeIfPresent(Int.self, forKey: .secured) ?? 0
        earnings = try container.decodeIfPresent(Double.self, forKey: .earnings) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(scans, forKey: .scans)
        try container.encode(offersSeen, forKey: .offersSeen)
        try container.encode(matches, forKey: .matches)
        try container.encode(secured, forKey: .secured)
        try container.encode(earnings, forKey: .earnings)
    }
}

struct ActivitySummary: Equatable {
    let scans: Int
    let matches: Int
    let secured: Int
    let earnings: Double

    static let empty = ActivitySummary(scans: 0, matches: 0, secured: 0, earnings: 0)
}

struct WeeklyEarningsGoalProgress: Equatable {
    let goal: Double
    let earned: Double

    var fraction: Double {
        guard goal > 0 else { return 0 }
        return min(max(earned / goal, 0), 1)
    }

    var percentageReached: Int {
        guard goal > 0 else { return 0 }
        return min(100, max(0, Int((earned / goal * 100).rounded())))
    }

    var remaining: Double {
        max(goal - earned, 0)
    }

    var isMet: Bool {
        earned + 0.005 >= goal
    }
}

enum ActivityDateFilter: Equatable {
    case all
    case today
    case yesterday
    case last7Days
    case last30Days
    case specific(Date)

    var title: String {
        switch self {
        case .all: "All dates"
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .last7Days: "Last 7 days"
        case .last30Days: "Last 30 days"
        case .specific(let date): date.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    func interval(now: Date = Date(), calendar: Calendar = .current) -> DateInterval? {
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        switch self {
        case .all:
            return nil
        case .today:
            return DateInterval(start: todayStart, end: tomorrowStart)
        case .yesterday:
            let start = calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
            return DateInterval(start: start, end: todayStart)
        case .last7Days:
            let start = calendar.date(byAdding: .day, value: -6, to: todayStart) ?? todayStart
            return DateInterval(start: start, end: tomorrowStart)
        case .last30Days:
            let start = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
            return DateInterval(start: start, end: tomorrowStart)
        case .specific(let date):
            let start = calendar.startOfDay(for: date)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            return DateInterval(start: start, end: end)
        }
    }
}

enum ActivityFilter {
    static func filter(
        _ records: [ActivityRecord],
        date: ActivityDateFilter,
        outcome: OfferOutcome?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ActivityRecord] {
        let interval = date.interval(now: now, calendar: calendar)
        return records
            .filter { record in
                if let outcome, record.outcome != outcome { return false }
                if let interval {
                    return record.timestamp >= interval.start && record.timestamp < interval.end
                }
                return true
            }
            .sorted { $0.timestamp > $1.timestamp }
    }
}

enum ActivitySummaryCalculator {
    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 1970,
            components.month ?? 1,
            components.day ?? 1
        )
    }

    static func todaySummary(
        now: Date = Date(),
        localDays: [String: ActivityDayStats],
        workerDays: [String: ActivityDayStats],
        calendar: Calendar = .current
    ) -> ActivitySummary {
        summary(
            from: calendar.startOfDay(for: now),
            to: now,
            localDays: localDays,
            workerDays: workerDays,
            calendar: calendar
        )
    }

    static func weekSummary(
        now: Date = Date(),
        localDays: [String: ActivityDayStats],
        workerDays: [String: ActivityDayStats],
        calendar: Calendar = .current
    ) -> ActivitySummary {
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start
            ?? calendar.startOfDay(for: now)
        return summary(
            from: weekStart,
            to: now,
            localDays: localDays,
            workerDays: workerDays,
            calendar: calendar
        )
    }

    static func summary(
        from start: Date,
        to end: Date,
        localDays: [String: ActivityDayStats],
        workerDays: [String: ActivityDayStats],
        calendar: Calendar = .current
    ) -> ActivitySummary {
        var scans = 0
        var matches = 0
        var secured = 0
        var earnings = 0.0

        var day = calendar.startOfDay(for: min(start, end))
        let lastDay = calendar.startOfDay(for: max(start, end))
        while day <= lastDay {
            let key = dayKey(for: day, calendar: calendar)
            for source in [localDays, workerDays] {
                if let stats = source[key] {
                    scans += stats.scans
                    matches += stats.matches
                    secured += stats.secured
                    earnings += stats.earnings
                }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        return ActivitySummary(scans: scans, matches: matches, secured: secured, earnings: earnings)
    }
}
