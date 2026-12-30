//
//  LogbookModels.swift
//  Flexbot
//

import Foundation

struct BlockLogEntry: Codable, Equatable, Identifiable {
    let offerId: String
    var miles: Double
    var expenses: Double

    var id: String { offerId }
}

struct LogbookBlock: Identifiable, Equatable {
    let offer: BlockOffer
    let acceptedAt: Date

    var id: String { offer.offerId }
    var pay: Double { offer.pay }
}

struct LogbookWeekSummary: Equatable {
    let miles: Double
    let expenses: Double
    let netEarnings: Double
}

enum LogbookCalculator {
    /// Combines accepted blocks from Activity history and locally saved accepted blocks.
    static func acceptedBlocks(
        activityRecords: [ActivityRecord],
        acceptedBlocks: [AcceptedBlock]
    ) -> [LogbookBlock] {
        var seen = Set<String>()
        var result: [LogbookBlock] = []

        for record in activityRecords where record.outcome == .accepted {
            if seen.insert(record.offer.offerId).inserted {
                result.append(
                    LogbookBlock(
                        offer: record.offer,
                        acceptedAt: record.timestamp
                    )
                )
            }
        }

        for block in acceptedBlocks where seen.insert(block.offer.offerId).inserted {
            result.append(
                LogbookBlock(
                    offer: block.offer,
                    acceptedAt: block.acceptedAt
                )
            )
        }

        return result
    }

    static func blocks(
        inWeekContaining date: Date,
        from blocks: [LogbookBlock],
        calendar: Calendar = .current
    ) -> [LogbookBlock] {
        let weekStart = WeekCalendar.mondayStart(of: date, calendar: calendar)
        guard let weekEnd = calendar.date(byAdding: .day, value: 7, to: weekStart) else {
            return []
        }
        return blocks
            .filter { block in
                block.offer.startTime >= weekStart && block.offer.startTime < weekEnd
            }
            .sorted { $0.offer.startTime < $1.offer.startTime }
    }

    static func summary(
        for blocks: [LogbookBlock],
        entries: [String: BlockLogEntry]
    ) -> LogbookWeekSummary {
        var miles = 0.0
        var expenses = 0.0
        var netEarnings = 0.0

        for block in blocks {
            let entry = entries[block.id]
            let blockMiles = entry?.miles ?? 0
            let blockExpenses = entry?.expenses ?? 0
            miles += blockMiles
            expenses += blockExpenses
            netEarnings += block.pay - blockExpenses
        }

        return LogbookWeekSummary(
            miles: miles,
            expenses: expenses,
            netEarnings: netEarnings
        )
    }

    static func netEarnings(for offer: BlockOffer, entry: BlockLogEntry?) -> Double {
        offer.pay - (entry?.expenses ?? 0)
    }
}
