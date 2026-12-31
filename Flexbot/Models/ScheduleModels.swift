//
//  ScheduleModels.swift
//  Flexbot
//

import Foundation

struct ScheduleWindow: Codable, Equatable, Identifiable {
    let id: UUID
    var startMinutes: Int
    var endMinutes: Int

    init(id: UUID = UUID(), startMinutes: Int, endMinutes: Int) {
        self.id = id
        self.startMinutes = startMinutes
        self.endMinutes = endMinutes
    }
}

struct ScheduleMinuteInterval: Equatable {
    let startMinutes: Int
    let endMinutes: Int
}

struct DaySchedule: Codable, Equatable {
    var isEnabled: Bool = true
    var windows: [ScheduleWindow] = [
        ScheduleWindow(startMinutes: 6 * 60, endMinutes: 22 * 60)
    ]
    var quietHoursEnabled: Bool = false
    var quietStartMinutes: Int = 22 * 60
    var quietEndMinutes: Int = 6 * 60

    static let defaultWeekday = DaySchedule()
    static let defaultWeekend = DaySchedule()

    init(
        isEnabled: Bool = true,
        windows: [ScheduleWindow] = [ScheduleWindow(startMinutes: 6 * 60, endMinutes: 22 * 60)],
        quietHoursEnabled: Bool = false,
        quietStartMinutes: Int = 22 * 60,
        quietEndMinutes: Int = 6 * 60
    ) {
        self.isEnabled = isEnabled
        self.windows = windows
        self.quietHoursEnabled = quietHoursEnabled
        self.quietStartMinutes = quietStartMinutes
        self.quietEndMinutes = quietEndMinutes
    }

    init(
        isEnabled: Bool = true,
        startMinutes: Int,
        endMinutes: Int,
        quietHoursEnabled: Bool = false,
        quietStartMinutes: Int = 22 * 60,
        quietEndMinutes: Int = 6 * 60
    ) {
        self.init(
            isEnabled: isEnabled,
            windows: [ScheduleWindow(startMinutes: startMinutes, endMinutes: endMinutes)],
            quietHoursEnabled: quietHoursEnabled,
            quietStartMinutes: quietStartMinutes,
            quietEndMinutes: quietEndMinutes
        )
    }

    enum CodingKeys: String, CodingKey {
        case isEnabled
        case windows
        case startMinutes
        case endMinutes
        case quietHoursEnabled
        case quietStartMinutes
        case quietEndMinutes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        quietHoursEnabled = try container.decodeIfPresent(Bool.self, forKey: .quietHoursEnabled) ?? false
        quietStartMinutes = try container.decodeIfPresent(Int.self, forKey: .quietStartMinutes) ?? 22 * 60
        quietEndMinutes = try container.decodeIfPresent(Int.self, forKey: .quietEndMinutes) ?? 6 * 60

        if let decodedWindows = try container.decodeIfPresent([ScheduleWindow].self, forKey: .windows) {
            windows = decodedWindows
        } else {
            let legacyStart = try container.decodeIfPresent(Int.self, forKey: .startMinutes) ?? 6 * 60
            let legacyEnd = try container.decodeIfPresent(Int.self, forKey: .endMinutes) ?? 22 * 60
            windows = [ScheduleWindow(startMinutes: legacyStart, endMinutes: legacyEnd)]
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(windows, forKey: .windows)
        try container.encode(quietHoursEnabled, forKey: .quietHoursEnabled)
        try container.encode(quietStartMinutes, forKey: .quietStartMinutes)
        try container.encode(quietEndMinutes, forKey: .quietEndMinutes)
    }

    func allows(minuteOfDay: Int) -> Bool {
        guard isEnabled else { return false }
        let normalized = ((minuteOfDay % 1440) + 1440) % 1440
        return effectiveScanIntervals.contains { interval in
            normalized >= interval.startMinutes && normalized < interval.endMinutes
        }
    }

    func pauseReason(minuteOfDay: Int) -> String? {
        if !isEnabled {
            return "No scanning scheduled for these days."
        }
        if windows.isEmpty {
            return "No scanning windows are set."
        }
        let normalized = ((minuteOfDay % 1440) + 1440) % 1440
        if effectiveScanIntervals.contains(where: { normalized >= $0.startMinutes && normalized < $0.endMinutes }) {
            return nil
        }
        if mergedScanIntervals.contains(where: { normalized >= $0.startMinutes && normalized < $0.endMinutes }) {
            if quietHoursEnabled,
               mergedQuietIntervals.contains(where: { normalized >= $0.startMinutes && normalized < $0.endMinutes }) {
                return "Quiet hours are on."
            }
        }
        return "Outside your scanning windows."
    }

    var mergedScanIntervals: [ScheduleMinuteInterval] {
        Self.merge(windows.flatMap { Self.intervals(start: $0.startMinutes, end: $0.endMinutes) })
    }

    var mergedQuietIntervals: [ScheduleMinuteInterval] {
        guard quietHoursEnabled else { return [] }
        return Self.merge(Self.intervals(start: quietStartMinutes, end: quietEndMinutes))
    }

    /// Scanning windows merged together and with quiet hours subtracted.
    var effectiveScanIntervals: [ScheduleMinuteInterval] {
        let merged = mergedScanIntervals
        let quiet = mergedQuietIntervals
        guard !quiet.isEmpty else { return merged }
        return Self.subtract(quiet, from: merged)
    }

    var activeTimelineSegments: [CalendarTimelineSegment] {
        effectiveScanIntervals.map { interval in
            CalendarTimelineSegment(
                startFraction: Double(interval.startMinutes) / 1440,
                lengthFraction: Double(interval.endMinutes - interval.startMinutes) / 1440
            )
        }
    }

    func windowsSummaryText() -> String {
        guard !windows.isEmpty else { return "No windows" }
        return windows
            .map { "\(FlexFormatters.clockTime(minutes: $0.startMinutes)) – \(FlexFormatters.clockTime(minutes: $0.endMinutes))" }
            .joined(separator: ", ")
    }

    static func minute(_ minute: Int, isInside start: Int, _ end: Int) -> Bool {
        let normalized = ((minute % 1440) + 1440) % 1440
        return intervals(start: start, end: end).contains { interval in
            normalized >= interval.startMinutes && normalized < interval.endMinutes
        }
    }

    static func timelineSegments(start: Int, end: Int) -> [CalendarTimelineSegment] {
        merge(intervals(start: start, end: end)).map { interval in
            CalendarTimelineSegment(
                startFraction: Double(interval.startMinutes) / 1440,
                lengthFraction: Double(interval.endMinutes - interval.startMinutes) / 1440
            )
        }
    }

    static func intervals(start: Int, end: Int) -> [ScheduleMinuteInterval] {
        let safeStart = ((start % 1440) + 1440) % 1440
        let safeEnd = ((end % 1440) + 1440) % 1440
        if safeStart == safeEnd {
            return [ScheduleMinuteInterval(startMinutes: 0, endMinutes: 1440)]
        }
        if safeStart < safeEnd {
            return [ScheduleMinuteInterval(startMinutes: safeStart, endMinutes: safeEnd)]
        }
        var result = [ScheduleMinuteInterval(startMinutes: safeStart, endMinutes: 1440)]
        if safeEnd > 0 {
            result.append(ScheduleMinuteInterval(startMinutes: 0, endMinutes: safeEnd))
        }
        return result
    }

    static func merge(_ intervals: [ScheduleMinuteInterval]) -> [ScheduleMinuteInterval] {
        let sorted = intervals
            .filter { $0.endMinutes > $0.startMinutes }
            .sorted { lhs, rhs in
                if lhs.startMinutes != rhs.startMinutes { return lhs.startMinutes < rhs.startMinutes }
                return lhs.endMinutes < rhs.endMinutes
            }
        var merged: [ScheduleMinuteInterval] = []
        for interval in sorted {
            if let last = merged.last, interval.startMinutes <= last.endMinutes {
                merged[merged.count - 1] = ScheduleMinuteInterval(
                    startMinutes: last.startMinutes,
                    endMinutes: max(last.endMinutes, interval.endMinutes)
                )
            } else {
                merged.append(interval)
            }
        }
        return merged
    }

    static func subtract(
        _ quiet: [ScheduleMinuteInterval],
        from scan: [ScheduleMinuteInterval]
    ) -> [ScheduleMinuteInterval] {
        var result: [ScheduleMinuteInterval] = []
        for interval in scan {
            var cursor = interval.startMinutes
            for block in quiet.sorted(by: { $0.startMinutes < $1.startMinutes }) {
                if block.endMinutes <= cursor { continue }
                if block.startMinutes >= interval.endMinutes { break }
                if block.startMinutes > cursor {
                    result.append(
                        ScheduleMinuteInterval(
                            startMinutes: cursor,
                            endMinutes: min(block.startMinutes, interval.endMinutes)
                        )
                    )
                }
                cursor = max(cursor, block.endMinutes)
                if cursor >= interval.endMinutes { break }
            }
            if cursor < interval.endMinutes {
                result.append(
                    ScheduleMinuteInterval(startMinutes: cursor, endMinutes: interval.endMinutes)
                )
            }
        }
        return result.filter { $0.endMinutes > $0.startMinutes }
    }
}

struct WeeklySummarySettings: Codable, Equatable {
    var weekday: Int = 2 // Calendar weekday: 1 Sunday ... 7 Saturday, default Monday
    var minutes: Int = 9 * 60
}

enum WeeklySummaryWeekday {
    /// Monday-first display order for the weekday picker.
    static let orderedWeekdays = [2, 3, 4, 5, 6, 7, 1]

    static func normalized(_ value: Int) -> Int {
        (1...7).contains(value) ? value : 2
    }

    static func name(for weekday: Int, calendar: Calendar = .current) -> String {
        let normalized = self.normalized(weekday)
        let symbols = calendar.weekdaySymbols
        let index = normalized - 1
        guard index >= 0, index < symbols.count else { return "Monday" }
        return symbols[index]
    }
}

struct ScheduleSettings: Codable, Equatable {
    var isEnabled: Bool = false
    var weekday: DaySchedule = .defaultWeekday
    var weekend: DaySchedule = .defaultWeekend
    var dailyDigestEnabled: Bool = true
    var dailyDigestMinutes: Int = 21 * 60
    var weeklySummary: WeeklySummarySettings? = nil

    static let `default` = ScheduleSettings()

    func profile(for date: Date, calendar: Calendar = .current) -> DaySchedule {
        let dayNumber = calendar.component(.weekday, from: date)
        return (dayNumber == 1 || dayNumber == 7) ? weekend : weekday
    }

    func allows(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard isEnabled else { return true }
        let minute = minuteOfDay(for: date, calendar: calendar)
        return profile(for: date, calendar: calendar).allows(minuteOfDay: minute)
    }

    /// Returns why scanning is paused at `date`, or nil when scanning is allowed.
    func pauseReason(at date: Date, calendar: Calendar = .current) -> String? {
        guard isEnabled else { return nil }
        let minute = minuteOfDay(for: date, calendar: calendar)
        return profile(for: date, calendar: calendar).pauseReason(minuteOfDay: minute)
    }

    func minuteOfDay(for date: Date, calendar: Calendar = .current) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// First minute at or after `date` where scanning is allowed, searching up to eight days.
    func nextAllowedStart(after date: Date, calendar: Calendar = .current) -> Date? {
        guard isEnabled else { return date }
        let start = calendar.date(bySetting: .second, value: 0, of: date) ?? date
        let begin = max(date, start)
        for offset in 0...(8 * 24 * 60) {
            guard let candidate = calendar.date(byAdding: .minute, value: offset, to: begin) else {
                break
            }
            if allows(candidate, calendar: calendar) {
                return candidate
            }
        }
        return nil
    }

    func weekSummaryText(calendar: Calendar = .current) -> String {
        let weekdayText = weekday.windowsSummaryText()
        let weekendText = weekend.windowsSummaryText()
        return "Mon–Fri \(weekdayText) · Sat–Sun \(weekendText)"
    }
}
