//
//  ScheduleModels.swift
//  Flexbot
//

import Foundation

struct DaySchedule: Codable, Equatable {
    var isEnabled: Bool = true
    var startMinutes: Int = 6 * 60
    var endMinutes: Int = 22 * 60
    var quietHoursEnabled: Bool = false
    var quietStartMinutes: Int = 22 * 60
    var quietEndMinutes: Int = 6 * 60

    static let defaultWeekday = DaySchedule()
    static let defaultWeekend = DaySchedule(isEnabled: true, startMinutes: 6 * 60, endMinutes: 22 * 60)

    func allows(minuteOfDay: Int) -> Bool {
        guard isEnabled else { return false }
        guard Self.minute(minuteOfDay, isInside: startMinutes, endMinutes) else { return false }
        if quietHoursEnabled && Self.minute(minuteOfDay, isInside: quietStartMinutes, quietEndMinutes) {
            return false
        }
        return true
    }

    func pauseReason(minuteOfDay: Int) -> String? {
        if !isEnabled {
            return "No scanning scheduled for these days."
        }
        if !Self.minute(minuteOfDay, isInside: startMinutes, endMinutes) {
            return "Outside your scanning window."
        }
        if quietHoursEnabled && Self.minute(minuteOfDay, isInside: quietStartMinutes, quietEndMinutes) {
            return "Quiet hours are on."
        }
        return nil
    }

    static func minute(_ minute: Int, isInside start: Int, _ end: Int) -> Bool {
        let normalized = ((minute % 1440) + 1440) % 1440
        let safeStart = ((start % 1440) + 1440) % 1440
        let safeEnd = ((end % 1440) + 1440) % 1440
        if safeStart == safeEnd { return true }
        if safeStart < safeEnd {
            return normalized >= safeStart && normalized < safeEnd
        }
        return normalized >= safeStart || normalized < safeEnd
    }
}

struct ScheduleSettings: Codable, Equatable {
    var isEnabled: Bool = false
    var weekday: DaySchedule = .defaultWeekday
    var weekend: DaySchedule = .defaultWeekend
    var dailyDigestEnabled: Bool = true
    var dailyDigestMinutes: Int = 21 * 60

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
        let weekdayText = "\(FlexFormatters.clockTime(minutes: weekday.startMinutes)) – \(FlexFormatters.clockTime(minutes: weekday.endMinutes))"
        let weekendText = "\(FlexFormatters.clockTime(minutes: weekend.startMinutes)) – \(FlexFormatters.clockTime(minutes: weekend.endMinutes))"
        return "Mon–Fri \(weekdayText) · Sat–Sun \(weekendText)"
    }
}
