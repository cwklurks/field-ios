// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import FieldKit

// Clear History's ranges, what each takes from the history and the past
// searches, and the History screen's days. The clock and the calendar are
// passed in, so every boundary is a fixed time.
struct HistoryClearingTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }

    /// Wednesday 10 December 2025, 14:30 in Paris.
    var now: Date { calendar.date(from: DateComponents(year: 2025, month: 12, day: 10, hour: 14, minute: 30))! }

    func at(day: Int, hour: Int, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2025, month: 12, day: day, hour: hour, minute: minute))!
    }

    func url(_ text: String) -> URL { URL(string: text)! }

    // MARK: - ranges

    @Test func eachRangeStartsWhereSafarisDoes() {
        #expect(ClearRange.lastHour.start(now: now, calendar: calendar) == at(day: 10, hour: 13, minute: 30))
        #expect(ClearRange.today.start(now: now, calendar: calendar) == at(day: 10, hour: 0))
        #expect(ClearRange.todayAndYesterday.start(now: now, calendar: calendar) == at(day: 9, hour: 0))
        #expect(ClearRange.all.start(now: now, calendar: calendar) == .distantPast)
    }

    @Test func theRangesAreOfferedShortestFirst() {
        #expect(ClearRange.allCases == [.lastHour, .today, .todayAndYesterday, .all])
        #expect(ClearRange.allCases.map(\.title) == ["The Last Hour", "Today", "Today and Yesterday", "All History"])
    }

    // MARK: - history

    @Test func aRangeTakesThePagesLastVisitedInIt() {
        var history = History()
        history.record(url("https://old.example/a"), title: "Old", now: at(day: 1, hour: 9))
        history.record(url("https://yesterday.example/b"), title: "Yesterday", now: at(day: 9, hour: 20))
        history.record(url("https://morning.example/c"), title: "Morning", now: at(day: 10, hour: 8))
        history.record(url("https://lately.example/d"), title: "Lately", now: at(day: 10, hour: 14))

        history.forget(since: ClearRange.lastHour.start(now: now, calendar: calendar))
        #expect(history.everything().map(\.key) == ["morning.example/c", "yesterday.example/b", "old.example/a"])
        // The site's own entry, credited by the visit, goes with it.
        #expect(history.visits["lately.example"] == nil)
        #expect(history.visits["morning.example"] != nil)

        history.forget(since: ClearRange.todayAndYesterday.start(now: now, calendar: calendar))
        #expect(history.everything().map(\.key) == ["old.example/a"])

        history.forget(since: ClearRange.all.start(now: now, calendar: calendar))
        #expect(history.visits.isEmpty)
    }

    /// History keeps each page's last visit, not every one: a page visited
    /// last week and again today goes whole when today is cleared.
    @Test func aPageVisitedAgainInTheRangeGoesWhole() {
        var history = History()
        history.record(url("https://example.com/a"), title: "A", now: at(day: 3, hour: 9))
        history.record(url("https://example.com/a"), title: "A", now: at(day: 10, hour: 9))
        history.forget(since: ClearRange.today.start(now: now, calendar: calendar))
        #expect(history.visits.isEmpty)
    }

    @Test func theRangeTakesPastSearchesToo() {
        var searches = Searches()
        searches.record("swift charts", now: at(day: 2, hour: 9))
        searches.record("swift concurrency", now: at(day: 10, hour: 14))
        searches.forget(since: ClearRange.lastHour.start(now: now, calendar: calendar))
        #expect(searches.count == 1)
        #expect(searches.asked["swift charts"] != nil)
    }

    // MARK: - days

    @Test func tracesAreGroupedByDayNewestFirst() {
        var history = History()
        history.record(url("https://a.example/1"), title: "1", now: at(day: 8, hour: 23, minute: 59))
        history.record(url("https://a.example/2"), title: "2", now: at(day: 9, hour: 0, minute: 1))
        history.record(url("https://a.example/3"), title: "3", now: at(day: 9, hour: 22))
        history.record(url("https://a.example/4"), title: "4", now: at(day: 10, hour: 14))

        let days = TraceDay.group(history.everything(), calendar: calendar)
        #expect(days.map(\.day) == [at(day: 10, hour: 0), at(day: 9, hour: 0), at(day: 8, hour: 0)])
        #expect(days.map { $0.traces.map(\.title) } == [["4"], ["3", "2"], ["1"]])
        #expect(TraceDay.group([], calendar: calendar).isEmpty)
    }

    @Test func todayAndYesterdayAreNamed() {
        let days = [at(day: 10, hour: 0), at(day: 9, hour: 0), at(day: 1, hour: 0)]
            .map { TraceDay(day: $0, traces: []) }
        let headings = days.map { $0.heading(now: now, calendar: calendar, locale: Locale(identifier: "en_US")) }
        #expect(headings[0] == "Today")
        #expect(headings[1] == "Yesterday")
        #expect(headings[2] == "Monday, December 1")
    }

    @Test func aDayInAnotherYearSaysWhichYear() {
        let day = TraceDay(day: calendar.date(from: DateComponents(year: 2024, month: 12, day: 1))!, traces: [])
        #expect(day.heading(now: now, calendar: calendar, locale: Locale(identifier: "en_US")) == "Sunday, December 1, 2024")
    }
}
