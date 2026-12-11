// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import Testing
@testable import FieldKit

/// A focus session: a goal, a length, and what it counts as it runs.
struct FocusSessionTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func session(_ length: FocusSession.Length = .minutes(25)) -> FocusSession {
        FocusSession(goal: "finish the chem lab report", length: length, now: now)!
    }

    @Test func aGoalIsAFewWords() {
        #expect(FocusSession(goal: "  essay outline \n", length: .open, now: now)?.goal == "essay outline")
        #expect(FocusSession(goal: "   ", length: .open, now: now) == nil)
        let long = String(repeating: "a", count: 300)
        #expect(FocusSession(goal: long, length: .open, now: now)?.goal.count == FocusSession.goalLimit)
    }

    @Test func itIsDueWhenItsLengthIsUp() {
        let timed = session(.minutes(25))
        #expect(timed.due == now + 25 * 60)
        #expect(timed.remaining(at: now + 60) == 1440.0)
        #expect(!timed.isDue(at: now + 25 * 60 - 1))
        #expect(timed.isDue(at: now + 25 * 60))
        // Never less than nothing.
        #expect(timed.remaining(at: now + 3600) == 0)
    }

    @Test func untilIStopIsNeverDue() {
        let open = session(.open)
        #expect(open.due == nil)
        #expect(open.remaining(at: now + 86_400) == nil)
        #expect(!open.isDue(at: now + 86_400))
    }

    @Test func theLengthsOnOffer() {
        #expect(FocusSession.Length.choices == [.minutes(25), .minutes(50), .minutes(60), .open])
        #expect(FocusSession.Length.choices.map(\.title) == ["25 min", "50 min", "1 hour", "Until I stop"])
    }

    @Test func pagesAreCountedByVerdict() {
        var s = session()
        s.judged(site: "libretexts.org", .on)
        s.judged(site: "libretexts.org", .on)
        s.judged(site: "youtube.com", .off)
        #expect(s.onPages == 2)
        #expect(s.offPages == 1)
        #expect(s.pulls == ["youtube.com": .init(pages: 1, seconds: 0)])
    }

    /// The goal's own sites: one that had an on-topic page vouches for its
    /// next. A feed never does.
    @Test func anOnTopicSiteIsKnown() {
        var s = session()
        s.judged(site: "libretexts.org", .on)
        s.judged(site: "youtube.com", .on)
        s.judged(site: "example.com", .off)
        #expect(s.known == ["libretexts.org"])
    }

    @Test func timeGoesToWhatWasOnScreen() {
        var s = session()
        s.judged(site: "youtube.com", .off)
        s.spent(40, site: "libretexts.org", .on)
        s.spent(20, site: "youtube.com", .off)
        s.spent(5, site: "youtube.com", .off)
        s.spent(-3, site: "youtube.com", .off)
        #expect(s.onSeconds == 40)
        #expect(s.offSeconds == 25)
        #expect(s.pulls["youtube.com"] == .init(pages: 1, seconds: 25))
    }

    /// Open anyway: the site isn't asked about again this session.
    @Test func anAllowedSiteIsNotAskedAboutAgain() {
        var s = session()
        #expect(s.asks(about: "youtube.com"))
        s.allowed(site: "youtube.com")
        #expect(!s.asks(about: "youtube.com"))
        #expect(s.asks(about: "reddit.com"))
    }

    @Test func theShelfKeepsEachPageOnce() {
        var s = session()
        let a = UUID(), b = UUID()
        s.shelved(a)
        s.shelved(b)
        s.shelved(a)
        #expect(s.later == [a, b])
        s.unshelved(a)
        #expect(s.later == [b])
    }

    @Test func endingStopsTheCount() {
        var s = session()
        s.end(at: now + 600)
        #expect(s.ended == now + 600)
        #expect(s.isOver)
        s.judged(site: "youtube.com", .off)
        s.spent(30, site: "youtube.com", .off)
        s.end(at: now + 900)
        #expect(s.offPages == 0)
        #expect(s.offSeconds == 0)
        #expect(s.ended == now + 600)
    }

    /// Found over when the app comes back: it ended when it was due, not
    /// when somebody looked.
    @Test func aSessionPastDueEndedWhenItWasDue() {
        var s = session(.minutes(25))
        s.end(at: now + 7200)
        #expect(s.ended == now + 25 * 60)
    }

    @Test func itSurvivesItsFile() throws {
        var s = session(.minutes(50))
        s.judged(site: "libretexts.org", .on)
        s.judged(site: "youtube.com", .off)
        s.spent(12, site: "youtube.com", .off)
        s.allowed(site: "youtube.com")
        s.shelved(UUID())
        let read = try JSONDecoder().decode(FocusSession.self, from: JSONEncoder().encode(s))
        #expect(read == s)
    }
}

/// What's kept of Focus between launches: the session running, and the
/// last one's summary for a week.
struct FocusRecordTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func ended(_ ago: TimeInterval) -> FocusSession {
        var s = FocusSession(goal: "essay", length: .minutes(25), now: now - ago - 1500)!
        s.end(at: now - ago)
        return s
    }

    @Test func theLastSummaryGoesAfterAWeek() {
        var record = FocusRecord(last: ended(6 * 86_400))
        record.tidy(now: now)
        #expect(record.last != nil)
        record = FocusRecord(last: ended(7 * 86_400 + 1))
        record.tidy(now: now)
        #expect(record.last == nil)
    }

    /// The app was closed over the end of a session: it's the last one now.
    @Test func aRunningSessionPastDueBecomesTheLast() {
        let started = now - 3600
        var record = FocusRecord(current: FocusSession(goal: "essay", length: .minutes(25), now: started)!, last: ended(60))
        record.tidy(now: now)
        #expect(record.current == nil)
        #expect(record.last?.started == started)
        #expect(record.last?.ended == started + 1500)
    }

    @Test func aRunningSessionStillInTimeRuns() {
        var record = FocusRecord(current: FocusSession(goal: "essay", length: .minutes(25), now: now - 60)!)
        record.tidy(now: now)
        #expect(record.current != nil)
        var open = FocusRecord(current: FocusSession(goal: "essay", length: .open, now: now - 90_000)!)
        open.tidy(now: now)
        #expect(open.current != nil)
    }

    @Test func noFileIsNothingKept() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("focus-\(UUID().uuidString).json")
        #expect(try FocusRecord.load(from: file) == FocusRecord())
    }

    @Test func itIsReadBackAsWritten() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("focus-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let record = FocusRecord(current: FocusSession(goal: "essay", length: .open, now: now)!, last: ended(60))
        try record.save(to: file)
        #expect(try FocusRecord.load(from: file) == record)
    }

    @Test func aFileThatIsNotOneIsSetAside() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("focus-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("focus.json")
        try Data("not json".utf8).write(to: file)
        #expect(try FocusRecord.load(from: file) == FocusRecord())
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
