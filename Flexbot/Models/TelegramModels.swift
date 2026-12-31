//
//  TelegramModels.swift
//  Flexbot
//

import Foundation

enum TelegramCommand: Equatable {
    case start
    case status
    case pause
    case resume
    case filters
    case stop
    case unknown(String)

    /// Returns `nil` when the text is not a bot command.
    static func parse(_ text: String) -> TelegramCommand? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return nil }

        let firstToken = trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .first
            .map(String.init) ?? ""
        guard firstToken.hasPrefix("/") else { return nil }

        let name = firstToken
            .dropFirst()
            .split(separator: "@", maxSplits: 1)
            .first
            .map(String.init)?
            .lowercased() ?? ""

        switch name {
        case "start": return .start
        case "status": return .status
        case "pause": return .pause
        case "resume": return .resume
        case "filters": return .filters
        case "stop": return .stop
        default: return .unknown(name)
        }
    }
}

enum TelegramInlineAction: Equatable {
    case pause
    case resume
    case snooze(Int)

    var callbackData: String {
        switch self {
        case .pause: "pause"
        case .resume: "resume"
        case .snooze(let minutes): "snooze:\(minutes)"
        }
    }

    static func parse(_ raw: String) -> TelegramInlineAction? {
        let value = raw.lowercased()
        if value == "pause" { return .pause }
        if value == "resume" { return .resume }
        if value.hasPrefix("snooze:") {
            let minutes = Int(value.dropFirst("snooze:".count))
            if let minutes, [15, 30, 60].contains(minutes) {
                return .snooze(minutes)
            }
        }
        return nil
    }
}

enum TelegramAlertKind: Equatable {
    case matched
    case accepted
    case missed

    var title: String {
        switch self {
        case .matched: "Matching block found"
        case .accepted: "Block secured"
        case .missed: "Matching block missed"
        }
    }

    var footer: String? {
        switch self {
        case .matched: "Accepting it now…"
        case .accepted: "Your block is locked in."
        case .missed: "Flexbot keeps hunting for the next match."
        }
    }
}

struct TelegramIncomingUpdate: Equatable {
    let updateId: Int
    let chatID: String?
    let messageText: String?
    let callbackQueryID: String?
    let callbackData: String?
}

enum TelegramChatID {
    /// Accepts numeric chat IDs, including negative group IDs.
    static func normalized(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let digits = trimmed.hasPrefix("-") ? trimmed.dropFirst() : Substring(trimmed)
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        return trimmed
    }
}

/// Snapshot of the app's scanner state used for Telegram status replies.
struct TelegramWorkerSnapshot: Equatable {
    let stateTitle: String
    let modeTitle: String
    let isConnected: Bool
    let scans: Int
    let offersSeen: Int
    let matches: Int
    let secured: Int
    let lastScanAt: Date?
    let filters: BlockFilters
    let warehouseSummary: String
}

enum TelegramMessageFormatter {
    static let commandSummary = "/status · /pause · /resume · /filters · /stop"

    static func alertText(kind: TelegramAlertKind, offer: BlockOffer, reason: String? = nil) -> String {
        var lines: [String] = ["Flexbot · \(kind.title)"]
        lines.append("Pay: \(offer.payText) (\(offer.hourlyRateText))")
        lines.append("Duration: \(FlexFormatters.duration(minutes: offer.durationMinutes))")
        lines.append("Warehouse: \(offer.warehouseName)")
        lines.append("Start: \(offer.fullDateText)")
        if let reason = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty {
            lines.append("Reason: \(reason)")
        }
        if let footer = kind.footer {
            lines.append("")
            lines.append(footer)
        }
        return lines.joined(separator: "\n")
    }

    static func statusText(_ snapshot: TelegramWorkerSnapshot) -> String {
        var lines: [String] = ["Flexbot status"]
        lines.append("State: \(snapshot.stateTitle)")
        lines.append("Mode: \(snapshot.modeTitle)")
        lines.append(
            "Scans: \(snapshot.scans) · Offers seen: \(snapshot.offersSeen) · Matches: \(snapshot.matches) · Secured: \(snapshot.secured)"
        )
        if let lastScanAt = snapshot.lastScanAt {
            lines.append("Last scan: \(lastScanAt.formatted(date: .omitted, time: .shortened))")
        }
        lines.append("Filters: \(filtersSummary(snapshot.filters, warehouses: snapshot.warehouseSummary))")
        return lines.joined(separator: "\n")
    }

    static func filtersText(filters: BlockFilters, warehouseSummary: String) -> String {
        var lines: [String] = ["Flexbot filters"]
        lines.append("Minimum pay: \(filters.minPayText)")
        lines.append("Minimum length: \(filters.durationText)")
        lines.append("Start window: \(filters.timeWindowText)")
        lines.append("Warehouses: \(warehouseSummary)")
        return lines.joined(separator: "\n")
    }

    static func startMessageText(botUsername: String?) -> String {
        var lines: [String] = ["Flexbot is connected to this chat."]
        if let botUsername = botUsername?.trimmingCharacters(in: .whitespacesAndNewlines), !botUsername.isEmpty {
            lines[0] = "Flexbot is connected through @\(botUsername)."
        }
        lines.append("")
        lines.append("You'll get alerts here when a matching block is found, accepted or missed.")
        lines.append("")
        lines.append("Commands: \(commandSummary)")
        return lines.joined(separator: "\n")
    }

    static func testMessageText(botUsername: String?) -> String {
        var lines: [String] = ["Flexbot test message"]
        if let botUsername = botUsername?.trimmingCharacters(in: .whitespacesAndNewlines), !botUsername.isEmpty {
            lines.append("Connected through @\(botUsername).")
        }
        lines.append("Telegram is connected. You'll get instant alerts for matching blocks, accepts and misses.")
        lines.append("")
        lines.append("Commands: \(commandSummary)")
        return lines.joined(separator: "\n")
    }

    static func helpText() -> String {
        "Available commands: \(commandSummary)"
    }

    static func dailyDigestText(date: Date, stats: ActivityDayStats) -> String {
        var lines: [String] = []
        lines.append("Flexbot daily digest · \(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))")
        lines.append("Scans: \(stats.scans)")
        lines.append("Offers seen: \(stats.offersSeen)")
        lines.append("Matches: \(stats.matches)")
        lines.append("Blocks accepted: \(stats.secured)")
        lines.append("Estimated earnings: \(FlexFormatters.money(stats.earnings))")
        return lines.joined(separator: "\n")
    }

    static func weeklySummaryText(_ data: WeeklySummaryData) -> String {
        let currentStart = data.weekStart.formatted(.dateTime.month(.abbreviated).day())
        let currentEnd = data.weekEnd.addingTimeInterval(-1).formatted(.dateTime.month(.abbreviated).day())
        let previousStart = data.weekStart.addingTimeInterval(-7 * 86400).formatted(.dateTime.month(.abbreviated).day())
        let previousEnd = data.weekStart.addingTimeInterval(-1).formatted(.dateTime.month(.abbreviated).day())

        let scanDiff = data.thisWeek.scans - data.previousWeek.scans
        let acceptedDiff = data.thisWeek.blocksAccepted - data.previousWeek.blocksAccepted
        let earningsDiff = data.thisWeek.estimatedEarnings - data.previousWeek.estimatedEarnings

        var lines: [String] = []
        lines.append("Flexbot weekly summary · \(currentStart) – \(currentEnd)")
        lines.append("")
        lines.append("This week · \(currentStart) – \(currentEnd)")
        lines.append("Scans: \(data.thisWeek.scans)")
        lines.append("Blocks accepted: \(data.thisWeek.blocksAccepted)")
        lines.append("Estimated earnings: \(FlexFormatters.money(data.thisWeek.estimatedEarnings))")
        lines.append("")
        lines.append("Previous week · \(previousStart) – \(previousEnd)")
        lines.append("Scans: \(data.previousWeek.scans)")
        lines.append("Blocks accepted: \(data.previousWeek.blocksAccepted)")
        lines.append("Estimated earnings: \(FlexFormatters.money(data.previousWeek.estimatedEarnings))")
        lines.append("")
        lines.append(
            "Change vs previous week: scans \(signedInt(scanDiff)) · accepted \(signedInt(acceptedDiff)) · earnings \(signedMoney(earningsDiff))"
        )
        lines.append(goalLine(data: data))
        if let top = data.topWarehouse {
            lines.append("Top warehouse: \(top.name) (\(FlexFormatters.money(top.earnings)))")
        } else {
            lines.append("Top warehouse: None yet")
        }
        return lines.joined(separator: "\n")
    }

    private static func goalLine(data: WeeklySummaryData) -> String {
        guard let goal = data.goal, goal > 0 else {
            return "Weekly goal: Not set"
        }
        let earned = data.thisWeek.estimatedEarnings
        let percentage = min(100, max(0, Int((earned / goal * 100).rounded())))
        let remaining = max(goal - earned, 0)
        let status = remaining > 0.005
            ? "\(FlexFormatters.money(remaining)) to go"
            : "Goal met"
        return "Weekly goal: \(FlexFormatters.money(goal)) · \(percentage)% reached · \(status)"
    }

    private static func signedInt(_ value: Int) -> String {
        value > 0 ? "+\(value)" : "\(value)"
    }

    private static func signedMoney(_ value: Double) -> String {
        if abs(value) < 0.005 { return FlexFormatters.money(0) }
        return value > 0
            ? "+\(FlexFormatters.money(value))"
            : "-\(FlexFormatters.money(abs(value)))"
    }

    private static func filtersSummary(_ filters: BlockFilters, warehouses: String) -> String {
        "\(filters.minPayText)+ · \(filters.durationText)+ · \(filters.timeWindowText) · \(warehouses)"
    }
}
