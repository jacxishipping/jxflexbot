//
//  CalendarModels.swift
//  Flexbot
//

import Foundation

struct CalendarTimelineSegment: Equatable {
    let startFraction: Double
    let lengthFraction: Double
}

extension DaySchedule {
    var scanningTimelineSegments: [CalendarTimelineSegment] {
        activeTimelineSegments
    }

    var quietTimelineSegments: [CalendarTimelineSegment] {
        mergedQuietIntervals.map { interval in
            CalendarTimelineSegment(
                startFraction: Double(interval.startMinutes) / 1440,
                lengthFraction: Double(interval.endMinutes - interval.startMinutes) / 1440
            )
        }
    }
}

enum WeekCalendar {
    /// Start of the Monday-based week containing `date`.
    static func mondayStart(of date: Date, calendar: Calendar = .current) -> Date {
        var weekCalendar = calendar
        weekCalendar.firstWeekday = 2
        let startOfDay = weekCalendar.startOfDay(for: date)
        let weekday = weekCalendar.component(.weekday, from: startOfDay) // 1 Sun ... 7 Sat
        let daysFromMonday = (weekday + 5) % 7
        return weekCalendar.date(byAdding: .day, value: -daysFromMonday, to: startOfDay) ?? startOfDay
    }

    static func weekDays(containing date: Date, calendar: Calendar = .current) -> [Date] {
        var weekCalendar = calendar
        weekCalendar.firstWeekday = 2
        let start = mondayStart(of: date, calendar: weekCalendar)
        return (0..<7).compactMap { offset in
            weekCalendar.date(byAdding: .day, value: offset, to: start)
        }
    }

    static func blocks(
        on day: Date,
        from records: [ActivityRecord],
        calendar: Calendar = .current
    ) -> [ActivityRecord] {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return []
        }
        return records
            .filter { record in
                record.outcome == .accepted
                    && record.offer.startTime < dayEnd
                    && record.offer.endTime > dayStart
            }
            .sorted { $0.offer.startTime < $1.offer.startTime }
    }
}
