//
//  FlexFormatters.swift
//  Flexbot
//

import Foundation

enum FlexFormatters {
    private static let currencyLock = NSLock()
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()

    static func money(_ amount: Double, currencyCode: String = "USD", showCents: Bool? = nil) -> String {
        let hasCents = abs(amount - amount.rounded()) > 0.005
        let usesCents = showCents ?? hasCents

        currencyLock.lock()
        defer { currencyLock.unlock() }

        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.locale = Locale(identifier: "en_US")
        formatter.minimumFractionDigits = usesCents ? 2 : 0
        formatter.maximumFractionDigits = usesCents ? 2 : 0
        return formatter.string(from: NSNumber(value: amount)) ?? "$\(Int(amount.rounded()))"
    }

    static func duration(minutes: Int) -> String {
        let safeMinutes = max(0, minutes)
        let hours = safeMinutes / 60
        let remainder = safeMinutes % 60
        if hours == 0 {
            return "\(remainder)m"
        }
        if remainder == 0 {
            return "\(hours)h"
        }
        return "\(hours)h \(remainder)m"
    }

    static func miles(_ value: Double) -> String {
        let safe = max(0, value)
        if abs(safe.rounded() - safe) < 0.005 {
            return "\(Int(safe.rounded())) mi"
        }
        return String(format: "%.1f mi", locale: Locale(identifier: "en_US_POSIX"), safe)
    }

    /// Formats a minute-of-day value for the time-window controls.
    static func clockTime(minutes: Int, calendar: Calendar = .current) -> String {
        let normalized = ((minutes % 1440) + 1440) % 1440
        let hour = normalized / 60
        let minute = normalized % 60
        let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
        return timeFormatter.string(from: date)
    }

    /// Amazon's Flex API expects a 24-hour HH:mm filter value.
    static func apiTime(minutes: Int) -> String {
        let clamped = min(max(minutes, 0), 1439)
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    static func minutes(from date: Date, calendar: Calendar = .current) -> Int {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    static func date(fromMinutes minutes: Int, calendar: Calendar = .current) -> Date {
        let normalized = ((minutes % 1440) + 1440) % 1440
        return calendar.date(bySettingHour: normalized / 60, minute: normalized % 60, second: 0, of: Date()) ?? Date()
    }

    static func dayLabel(for date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) {
            return "Today"
        }
        if calendar.isDateInTomorrow(date) {
            return "Tomorrow"
        }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    static func weekdayDate(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    static func timeRange(start: Date, end: Date) -> String {
        let startText = start.formatted(date: .omitted, time: .shortened)
        let endText = end.formatted(date: .omitted, time: .shortened)
        return "\(startText) – \(endText)"
    }
}
