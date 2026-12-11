// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

// Clear History, and the History screen's days. History keeps each page's
// last visit and how many there were, not every visit, so a range takes the
// pages last visited in it, whole.

/// How far back Clear History goes, as Safari offers it.
public enum ClearRange: CaseIterable, Sendable {
    case lastHour, today, todayAndYesterday, all

    public var title: String {
        switch self {
        case .lastHour: "The Last Hour"
        case .today: "Today"
        case .todayAndYesterday: "Today and Yesterday"
        case .all: "All History"
        }
    }

    /// Everything from here on goes.
    public func start(now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .lastHour: now.addingTimeInterval(-3_600)
        case .today: calendar.startOfDay(for: now)
        case .todayAndYesterday:
            calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? calendar.startOfDay(for: now)
        case .all: .distantPast
        }
    }
}

extension History {
    public var isEmpty: Bool { visits.isEmpty }

    /// Every page last visited at `start` or later.
    public mutating func forget(since start: Date) {
        visits = visits.filter { $0.value.last < start }
    }
}

extension Searches {
    /// Every search last made at `start` or later.
    public mutating func forget(since start: Date) {
        asked = asked.filter { $0.value.last < start }
    }
}

/// One day of the History screen: its pages, newest first.
public struct TraceDay: Identifiable, Equatable, Sendable {
    /// The day's first moment.
    public let day: Date
    public let traces: [History.Trace]

    public var id: Date { day }

    public init(day: Date, traces: [History.Trace]) {
        self.day = day
        self.traces = traces
    }

    /// `traces` newest first, as `History.everything` gives them, cut where
    /// the day changes.
    public static func group(_ traces: [History.Trace], calendar: Calendar = .current) -> [TraceDay] {
        var days: [TraceDay] = []
        var current: (day: Date, traces: [History.Trace])?
        for trace in traces {
            let day = calendar.startOfDay(for: trace.last)
            if let open = current, open.day == day {
                current = (day, open.traces + [trace])
            } else {
                if let open = current { days.append(TraceDay(day: open.day, traces: open.traces)) }
                current = (day, [trace])
            }
        }
        if let open = current { days.append(TraceDay(day: open.day, traces: open.traces)) }
        return days
    }

    /// Today, Yesterday, or the weekday and date, with the year when it
    /// isn't this one.
    public func heading(now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        var style = Date.FormatStyle(date: .complete, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        if calendar.component(.year, from: day) == calendar.component(.year, from: now) {
            style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.wide).month(.wide).day()
        }
        return day.formatted(style)
    }
}
