// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import Foundation

/// `-FieldSeedFocus running` or `ended`: a made-up session for the tours
/// and the screenshots, taken from the launch arguments only, as Saved's
/// seed is. A seeded launch never reads or writes focus.json.
enum FocusSeed: String {
    /// Seven minutes into twenty-five.
    case running
    /// One that ran its twenty-five minutes, with some drift.
    case ended

    nonisolated static var launch: FocusSeed? {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        return (arguments["FieldSeedFocus"] as? String).flatMap(FocusSeed.init(rawValue:))
    }

    /// `later` are saved pages to put on its shelf.
    func record(now: Date, later: [UUID]) -> FocusRecord {
        let minute: TimeInterval = 60
        switch self {
        case .running:
            var session = FocusSession(goal: "Finish the chem lab report", length: .minutes(25), now: now - 7 * minute)!
            for _ in 0..<3 { session.judged(site: "libretexts.org", .on) }
            session.spent(6 * minute, site: "libretexts.org", .on)
            return FocusRecord(current: session)
        case .ended:
            var session = FocusSession(goal: "Finish the chem lab report", length: .minutes(25), now: now - 40 * minute)!
            for _ in 0..<5 { session.judged(site: "libretexts.org", .on) }
            for _ in 0..<3 { session.judged(site: "wikipedia.org", .on) }
            session.spent(12 * minute, site: "libretexts.org", .on)
            session.spent(7 * minute, site: "wikipedia.org", .on)
            for _ in 0..<3 { session.judged(site: "youtube.com", .off) }
            session.spent(4 * minute, site: "youtube.com", .off)
            for _ in 0..<2 { session.judged(site: "reddit.com", .off) }
            session.spent(2 * minute, site: "reddit.com", .off)
            session.judged(site: "instagram.com", .off)
            session.spent(20, site: "instagram.com", .off)
            later.forEach { session.shelved($0) }
            session.end(at: now - 15 * minute)
            return FocusRecord(last: session)
        }
    }

    /// What the ended one put off, saved if they aren't.
    static let shelf: [(URL, String)] = [
        (URL(string: "https://www.youtube.com/watch?v=field-seed-1")!, "How a mechanical watch works"),
        (URL(string: "https://www.reddit.com/r/desks/comments/field-seed-2")!, "The best desk lamp under $50?"),
    ]
}
