// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

// How a session went: one sentence, the time and pages on topic and off,
// and the sites that pulled away, worst first. Worked out from the session
// whenever it's shown; nothing more is kept than the session itself.

public struct FocusSummary: Equatable, Sendable {
    public struct Pull: Equatable, Sendable, Identifiable {
        public let site: String
        public let pages: Int
        public let seconds: TimeInterval

        public var id: String { site }
        /// "4 min · 2 pages"; under a minute, only the pages.
        public var line: String { FocusSummary.line(seconds, pages) ?? FocusSummary.pages(pages) }
    }

    public let goal: String
    public let started: Date
    /// How long it ran: to its end, or to `now` for one still going.
    public let ran: TimeInterval
    public let onSeconds: TimeInterval
    public let offSeconds: TimeInterval
    public let onPages: Int
    public let offPages: Int
    public let pulls: [Pull]
    public let later: [UUID]

    public init(_ session: FocusSession, now: Date = .now) {
        goal = session.goal
        started = session.started
        ran = max(0, (session.ended ?? now).timeIntervalSince(session.started))
        onSeconds = session.onSeconds
        offSeconds = session.offSeconds
        onPages = session.onPages
        offPages = session.offPages
        later = session.later
        pulls = session.pulls.map { Pull(site: $0.key, pages: $0.value.pages, seconds: $0.value.seconds) }
            .sorted {
                if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
                if $0.pages != $1.pages { return $0.pages > $1.pages }
                return $0.site < $1.site
            }
    }

    /// A minute or more off topic is drift; less is a glance.
    public var drifted: Bool { offSeconds >= 60 }

    public var headline: String {
        if onPages + offPages == 0 { return "No pages opened." }
        return drift ?? (offPages == 0 ? "On topic the whole way." : glance)
    }

    /// The same, of a session still running.
    public var soFar: String {
        if onPages + offPages == 0 { return "No pages yet." }
        return drift ?? (offPages == 0 ? "On topic so far." : glance)
    }

    /// Off-topic pages left inside a minute. Beside real time on topic
    /// that's barely drifting; in a session too short for time to say
    /// much, the pages say it, as the bar under the sentence does.
    private var glance: String {
        if let onShare, onShare >= 0.8 { return "Barely drifted." }
        return "\(offPages) of \(Self.pages(onPages + offPages)) off topic."
    }

    /// What there is to say of the off-topic pages, if anything: the time
    /// on them, or that they were put off. Ones left inside a minute and
    /// not put off are a glance, and say nothing here.
    private var drift: String? {
        if drifted {
            let total = onSeconds + offSeconds
            if total < 3600 { return "You drifted for \(Int(offSeconds / 60)) of \(Int(total / 60)) min." }
            return "You drifted for \(Self.span(offSeconds)) of \(Self.span(total))."
        }
        return later.isEmpty ? nil : "On topic. \(Self.pages(later.count)) can wait."
    }

    /// How much of the judged time was on topic, 0 to 1: by pages when no
    /// time was counted, nil when nothing was judged.
    public var onShare: Double? {
        let time = onSeconds + offSeconds
        if time >= 1 { return onSeconds / time }
        let pages = onPages + offPages
        return pages > 0 ? Double(onPages) / Double(pages) : nil
    }

    public var onLine: String { Self.line(onSeconds, onPages) ?? "Nothing" }
    public var offLine: String { Self.line(offSeconds, offPages) ?? "Nothing" }

    /// How long it ran.
    public var length: String { Self.span(ran) }

    /// The last session in a line: "25 min, drifted 6 min".
    public var brief: String {
        drifted ? "\(length), drifted \(Self.span(offSeconds))" : length
    }

    // MARK: - saying it

    /// "under a minute", "19 min", "1 h", "1 h 5 min".
    public static func span(_ seconds: TimeInterval) -> String {
        // To the second first: 25 minutes less a rounding error is 25.
        let minutes = Int(max(0, seconds).rounded()) / 60
        if minutes < 1 { return "under a minute" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    public static func pages(_ count: Int) -> String {
        count == 1 ? "1 page" : "\(count) pages"
    }

    /// The time, when it's a minute or more, then the pages; nil for neither.
    static func line(_ seconds: TimeInterval, _ count: Int) -> String? {
        var parts: [String] = []
        if seconds >= 60 { parts.append(span(seconds)) }
        if count > 0 { parts.append(pages(count)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
