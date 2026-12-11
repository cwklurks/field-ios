// Adapted from Search by Office Commun (github.com/driceroland/Search), MIT License. See NOTICE.md.
import Foundation

// Tabs you aren't using, put to sleep.
//
// A page keeps its whole content process, a hundred megabytes or more, for as
// long as its web view exists, and iOS kills the app long before a Mac would
// start to swap. So only the tab on screen and the couple used just before it
// keep theirs. The others keep what it takes to come back where they were
// (their interaction state and a picture), and give the rest back.
//
// A tab that's doing something waking couldn't give back (playing sound, on
// a call) is held awake, whatever the count says.
//
// Saving battery (Low Power Mode is on), fewer stay awake and none for long:
// an awake page keeps its timers and scripts running even off screen.

public enum Sleep {
    /// Awake besides the one on screen, when memory isn't short.
    public static let recent = 2
    /// Awake besides the one on screen, while saving battery.
    public static let recentSaving = 1
    /// While saving battery, how long a tab off screen keeps its web view.
    public static let idle: TimeInterval = 60

    public enum Pressure: Sendable {
        case normal
        /// iOS said memory is short: only the tab on screen stays.
        case warning
    }

    public struct Tab: Sendable {
        public var id: UUID
        /// When it was last on screen.
        public var seen: Date
        /// Has a web view.
        public var awake: Bool
        /// Can't sleep now, whatever the count says.
        public var held: Bool

        public init(id: UUID, seen: Date, awake: Bool, held: Bool = false) {
            self.id = id
            self.seen = seen
            self.awake = awake
            self.held = held
        }
    }

    /// The tabs to put to sleep, the one left longest first.
    public static func toSleep(
        _ tabs: [Tab], active: UUID, pressure: Pressure, saving: Bool = false, now: Date = .now
    ) -> [UUID] {
        let keep = pressure == .warning ? 0 : saving ? recentSaving : recent
        let candidates = tabs
            .filter { $0.awake && !$0.held && $0.id != active }
            .sorted { $0.seen > $1.seen }
        let kept = candidates.prefix(keep).filter { !saving || now.timeIntervalSince($0.seen) <= idle }
        return candidates.filter { tab in !kept.contains { $0.id == tab.id } }.reversed().map(\.id)
    }

    /// When a tab still awake will have been idle too long, while saving:
    /// the one moment worth looking again, rather than a timer that ticks.
    /// One already past (a tab kept awake by what's typed in it) isn't.
    public static func nextIdle(_ tabs: [Tab], active: UUID, saving: Bool, now: Date = .now) -> Date? {
        guard saving else { return nil }
        return tabs
            .filter { $0.awake && !$0.held && $0.id != active }
            .map { $0.seen.addingTimeInterval(idle) }
            .filter { $0 > now }
            .min()
    }
}
