// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
@testable import FieldKit

/// Quiet: one switch for every page, and sites it's turned off for. The
/// sites turned off in everyday tabs are kept; one turned off in Private is
/// forgotten with the session, and the switch itself is the same in both.
struct QuietTests {
    @Test func offUntilTurnedOn() {
        let quiet = QuietChoices()
        #expect(!quiet.isOn)
        #expect(!quiet.isOn(for: "example.com", privately: false))
        #expect(!quiet.isOn(for: "example.com", privately: true))
    }

    @Test func onForEverySiteAndPagesWithNone() {
        var quiet = QuietChoices()
        quiet.isOn = true
        #expect(quiet.isOn(for: "example.com", privately: false))
        #expect(quiet.isOn(for: "example.com", privately: true))
        #expect(quiet.isOn(for: nil, privately: false))
    }

    @Test func aSiteCanBeLeftOut() {
        var quiet = QuietChoices(kept: QuietSettings(isOn: true))
        quiet.set(false, for: "news.com", privately: false)
        #expect(!quiet.isOn(for: "news.com", privately: false))
        #expect(quiet.isOn(for: "other.com", privately: false))
        #expect(quiet.kept.off == ["news.com"])
        quiet.set(true, for: "news.com", privately: false)
        #expect(quiet.isOn(for: "news.com", privately: false))
        #expect(quiet.kept.off.isEmpty)
    }

    /// Turned off everywhere, a site left out stays left out for when it's
    /// back on: the switch doesn't forget your exceptions.
    @Test func theExceptionsOutlastTheSwitch() {
        var quiet = QuietChoices(kept: QuietSettings(isOn: true))
        quiet.set(false, for: "news.com", privately: false)
        quiet.isOn = false
        #expect(!quiet.isOn(for: "other.com", privately: false))
        quiet.isOn = true
        #expect(!quiet.isOn(for: "news.com", privately: false))
    }

    @Test func privateStartsFromEverydayAndKeepsItsOwnUntilItEnds() {
        var quiet = QuietChoices(kept: QuietSettings(isOn: true, off: ["kept.com"]))
        #expect(!quiet.isOn(for: "kept.com", privately: true))
        quiet.set(false, for: "secret.com", privately: true)
        quiet.set(true, for: "kept.com", privately: true)
        #expect(!quiet.isOn(for: "secret.com", privately: true))
        #expect(quiet.isOn(for: "kept.com", privately: true))
        // Nothing Private did is written down, or seen by everyday tabs.
        #expect(quiet.kept.off == ["kept.com"])
        #expect(quiet.isOn(for: "secret.com", privately: false))
        quiet.endPrivate()
        #expect(quiet.isOn(for: "secret.com", privately: true))
        #expect(!quiet.isOn(for: "kept.com", privately: true))
    }

    @Test func keptAsJSON() throws {
        let settings = QuietSettings(isOn: true, off: ["b.com", "a.com"])
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(QuietSettings.self, from: data) == settings)
        #expect(settings.sites == ["a.com", "b.com"])
    }
}
