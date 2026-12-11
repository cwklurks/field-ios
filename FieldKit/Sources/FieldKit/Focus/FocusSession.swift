// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

// A focus session: the goal, how long it runs, and what it counts while it
// does. It keeps sites and numbers, never the pages themselves: how many
// were on topic and off, how long each kind was on screen, which sites
// pulled away, and which saved pages were put off for later. A plain value;
// the app says what happened and when to write it down.

public struct FocusSession: Codable, Equatable, Sendable {
    public enum Length: Codable, Equatable, Hashable, Sendable {
        case minutes(Int)
        /// Until I stop.
        case open

        public static let choices: [Length] = [.minutes(25), .minutes(50), .minutes(60), .open]

        public var title: String {
            switch self {
            case .open: "Until I stop"
            case .minutes(let n) where n % 60 == 0: n == 60 ? "1 hour" : "\(n / 60) hours"
            case .minutes(let n): "\(n) min"
            }
        }
    }

    /// What one off-topic site took.
    public struct Pull: Codable, Equatable, Sendable {
        public var pages: Int
        public var seconds: TimeInterval

        public init(pages: Int = 0, seconds: TimeInterval = 0) {
            self.pages = pages
            self.seconds = seconds
        }
    }

    public static let goalLimit = 80

    public let goal: String
    public let started: Date
    public let length: Length
    public private(set) var ended: Date?
    public private(set) var onPages = 0
    public private(set) var offPages = 0
    public private(set) var onSeconds: TimeInterval = 0
    public private(set) var offSeconds: TimeInterval = 0
    /// The off-topic sites, by registrable domain.
    public private(set) var pulls: [String: Pull] = [:]
    /// Sites that had an on-topic page, which vouch for their next.
    public private(set) var known: Set<String> = []
    /// Sites opened anyway: not asked about again.
    public private(set) var quiet: Set<String> = []
    /// The saved pages put off for later, in the order they were.
    public private(set) var later: [UUID] = []

    /// Nil for a goal with nothing in it.
    public init?(goal: String, length: Length, now: Date = .now) {
        let goal = goal.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !goal.isEmpty else { return nil }
        self.goal = String(goal.prefix(Self.goalLimit))
        self.length = length
        started = now
    }

    // MARK: - time

    /// When it ends by itself; nil for one that runs until it's stopped.
    public var due: Date? {
        guard case .minutes(let n) = length else { return nil }
        return started.addingTimeInterval(TimeInterval(n) * 60)
    }

    public func remaining(at now: Date) -> TimeInterval? {
        due.map { max(0, $0.timeIntervalSince(now)) }
    }

    public func isDue(at now: Date) -> Bool {
        due.map { now >= $0 } ?? false
    }

    public var isOver: Bool { ended != nil }

    /// Stopped, or found past due: then it ended when it was due.
    public mutating func end(at now: Date) {
        guard ended == nil else { return }
        ended = due.map { min($0, now) } ?? now
    }

    // MARK: - what it counts

    /// A page was judged. An on-topic one makes its site known, unless
    /// the site is a feed, where one good page says nothing of the next.
    public mutating func judged(site: String, _ verdict: FocusRules.Verdict, feeds: Set<String> = []) {
        guard !isOver else { return }
        switch verdict {
        case .on:
            onPages += 1
            if !FocusRules.isFeed(site, also: feeds) { known.insert(site) }
        case .off:
            offPages += 1
            pulls[site, default: Pull()].pages += 1
        }
    }

    /// `seconds` more with a page of that kind on screen.
    public mutating func spent(_ seconds: TimeInterval, site: String, _ verdict: FocusRules.Verdict) {
        guard !isOver, seconds > 0 else { return }
        switch verdict {
        case .on:
            onSeconds += seconds
        case .off:
            offSeconds += seconds
            pulls[site, default: Pull()].seconds += seconds
        }
    }

    /// Open anyway.
    public mutating func allowed(site: String) {
        quiet.insert(site)
    }

    public func asks(about site: String) -> Bool {
        !quiet.contains(site)
    }

    /// Save for later: the saved page's id.
    public mutating func shelved(_ id: UUID) {
        guard !later.contains(id) else { return }
        later.append(id)
    }

    public mutating func unshelved(_ id: UUID) {
        later.removeAll { $0 == id }
    }
}

/// What focus.json holds: the session running, so it outlives the app
/// being closed under it, and the last one ended, for its summary.
public struct FocusRecord: Codable, Equatable, Sendable {
    public var current: FocusSession?
    public var last: FocusSession?

    /// How long the last summary is kept.
    public static let keptFor: TimeInterval = 7 * 86_400

    public init(current: FocusSession? = nil, last: FocusSession? = nil) {
        self.current = current
        self.last = last
    }

    /// A session that came due while the app was closed is the last one
    /// now, and a last one older than a week goes.
    public mutating func tidy(now: Date) {
        if var running = current, running.isDue(at: now) {
            running.end(at: now)
            current = nil
            last = running
        }
        if let ended = last?.ended, now.timeIntervalSince(ended) > Self.keptFor { last = nil }
    }

    /// No file is nothing kept, and so is a file that isn't one, which is
    /// set aside first.
    public static func load(from file: URL) throws -> FocusRecord {
        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return FocusRecord()
        }
        guard let read = try? JSONDecoder().decode(FocusRecord.self, from: data) else {
            Store.quarantine(file)
            return FocusRecord()
        }
        return read
    }

    public func save(to file: URL) throws {
        let data = try JSONEncoder().encode(self)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
    }
}
