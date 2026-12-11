// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import Testing
@testable import FieldKit

/// How a session went, in a sentence and a few numbers.
struct FocusSummaryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func session(_ build: (inout FocusSession) -> Void = { _ in }) -> FocusSummary {
        var s = FocusSession(goal: "finish the chem lab report", length: .minutes(25), now: now)!
        build(&s)
        s.end(at: now + 25 * 60)
        return FocusSummary(s)
    }

    @Test func spansReadAsAPersonSaysThem() {
        #expect(FocusSummary.span(0) == "under a minute")
        #expect(FocusSummary.span(59) == "under a minute")
        #expect(FocusSummary.span(60) == "1 min")
        #expect(FocusSummary.span(19 * 60 + 40) == "19 min")
        #expect(FocusSummary.span(3600) == "1 h")
        #expect(FocusSummary.span(3600 + 5 * 60) == "1 h 5 min")
        #expect(FocusSummary.pages(1) == "1 page")
        #expect(FocusSummary.pages(3) == "3 pages")
    }

    @Test func nothingOpenedSaysSo() {
        let summary = session()
        #expect(summary.headline == "No pages opened.")
        #expect(summary.onShare == nil)
        #expect(summary.length == "25 min")
    }

    @Test func onTopicTheWholeWay() {
        let summary = session {
            $0.judged(site: "libretexts.org", .on)
            $0.spent(20 * 60, site: "libretexts.org", .on)
        }
        #expect(summary.headline == "On topic the whole way.")
        #expect(summary.onShare == 1)
        #expect(summary.onLine == "20 min · 1 page")
        #expect(summary.offLine == "Nothing")
        #expect(summary.pulls.isEmpty)
    }

    /// Off-topic pages that were all put off: they waited, and nothing drifted.
    @Test func pagesThatWaitedAreNotDrift() {
        let summary = session {
            $0.judged(site: "libretexts.org", .on)
            $0.spent(20 * 60, site: "libretexts.org", .on)
            $0.judged(site: "youtube.com", .off)
            $0.judged(site: "reddit.com", .off)
            $0.shelved(UUID())
            $0.shelved(UUID())
        }
        #expect(summary.headline == "On topic. 2 pages can wait.")
        #expect(summary.offLine == "2 pages")
    }

    /// Off-topic pages opened and left inside a minute, none put off: not
    /// drift, and not the whole way either.
    @Test func aGlanceIsSaidAsOne() {
        let summary = session {
            $0.judged(site: "libretexts.org", .on)
            $0.spent(20 * 60, site: "libretexts.org", .on)
            $0.judged(site: "youtube.com", .off)
            $0.spent(20, site: "youtube.com", .off)
        }
        #expect(summary.headline == "Barely drifted.")
        #expect(summary.soFar == "Barely drifted.")
    }

    /// A session too short for its time to say much is said by its pages,
    /// as its bar is drawn.
    @Test func aShortSessionIsSaidByItsPages() {
        let summary = session {
            $0.judged(site: "libretexts.org", .on)
            $0.spent(8, site: "libretexts.org", .on)
            $0.judged(site: "youtube.com", .off)
            $0.judged(site: "youtube.com", .off)
            $0.judged(site: "reddit.com", .off)
            $0.spent(30, site: "youtube.com", .off)
        }
        #expect(summary.headline == "3 of 4 pages off topic.")
        #expect(summary.soFar == "3 of 4 pages off topic.")
    }

    /// While it runs, the same sentence in the present.
    @Test func aRunningSessionIsSaidSoFar() {
        #expect(session().soFar == "No pages yet.")
        let on = session {
            $0.judged(site: "libretexts.org", .on)
            $0.spent(5 * 60, site: "libretexts.org", .on)
        }
        #expect(on.soFar == "On topic so far.")
        let drifted = session {
            $0.judged(site: "libretexts.org", .on)
            $0.spent(19 * 60, site: "libretexts.org", .on)
            $0.judged(site: "youtube.com", .off)
            $0.spent(6 * 60, site: "youtube.com", .off)
        }
        #expect(drifted.soFar == drifted.headline)
    }

    @Test func aSpanIsRoundedToTheSecondFirst() {
        #expect(FocusSummary.span(25 * 60 - 0.0001) == "25 min")
        #expect(FocusSummary.span(59.4) == "under a minute")
    }

    @Test func driftIsSaidInMinutes() {
        let summary = session {
            $0.judged(site: "libretexts.org", .on)
            $0.spent(19 * 60, site: "libretexts.org", .on)
            $0.judged(site: "youtube.com", .off)
            $0.spent(6 * 60, site: "youtube.com", .off)
        }
        #expect(summary.headline == "You drifted for 6 of 25 min.")
        #expect(summary.onShare == 19.0 / 25.0)
        #expect(summary.onLine == "19 min · 1 page")
        #expect(summary.offLine == "6 min · 1 page")
    }

    @Test func theSitesThatPulledMostComeFirst() {
        let summary = session {
            $0.judged(site: "reddit.com", .off)
            $0.spent(60, site: "reddit.com", .off)
            $0.judged(site: "youtube.com", .off)
            $0.judged(site: "youtube.com", .off)
            $0.spent(240, site: "youtube.com", .off)
            $0.judged(site: "x.com", .off)
            $0.judged(site: "bsky.app", .off)
        }
        #expect(summary.pulls.map(\.site) == ["youtube.com", "reddit.com", "bsky.app", "x.com"])
        #expect(summary.pulls[0].line == "4 min · 2 pages")
        #expect(summary.pulls[2].line == "1 page")
    }

    /// Stopped early, it says how long it ran, not how long was planned.
    @Test func theLengthIsWhatWasRun() {
        var s = FocusSession(goal: "essay", length: .minutes(50), now: now)!
        s.end(at: now + 12 * 60)
        #expect(FocusSummary(s).length == "12 min")
        var open = FocusSession(goal: "essay", length: .open, now: now)!
        open.end(at: now + 3900)
        #expect(FocusSummary(open).length == "1 h 5 min")
    }

    /// The line the start sheet shows for the last session.
    @Test func theLastSessionInOneLine() {
        let drifted = session {
            $0.judged(site: "youtube.com", .off)
            $0.spent(6 * 60, site: "youtube.com", .off)
        }
        #expect(drifted.brief == "25 min, drifted 6 min")
        #expect(session().brief == "25 min")
    }
}
