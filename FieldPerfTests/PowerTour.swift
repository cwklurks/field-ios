// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import XCTest

/// Not a pass or fail: eight tabs whose pages tick, each visited by swiping
/// along the bar, then two minutes left alone, with and without saving battery.
/// scripts/perf/power.sh runs it and reads the app's and its web content
/// processes' CPU time from the Mac while they pass, between the
/// "power.idle" lines this prints.
final class PowerTour: XCTestCase {
    @MainActor func testIdleNotSaving() async throws { try await tour(saving: false) }
    @MainActor func testIdleSaving() async throws { try await tour(saving: true) }

    @MainActor private func tour(saving: Bool) async throws {
        let app = Harness.app()
        app.launchArguments = ["-welcomed", "YES", "-bar.look", "glass",
                               "-FieldSeedTabs", "8", "-FieldSeedBusy", "YES",
                               "-FieldPowerSaving", saving ? "YES" : "NO"]
        app.launch()
        let bar = try app.required("bar", timeout: 15)
        try await Task.sleep(for: .seconds(2))
        // Each tab along wakes as it's placed, and paints.
        for _ in 0..<7 {
            bar.swipeRight(velocity: .default)
            try await Task.sleep(for: .seconds(1.5))
        }
        let idle = Double(ProcessInfo.processInfo.environment["FIELD_POWER_IDLE"] ?? "") ?? 120
        print("power.idle begin \(Date().timeIntervalSince1970) saving=\(saving)")
        try await Task.sleep(for: .seconds(idle))
        print("power.idle end \(Date().timeIntervalSince1970)")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "after idle, saving \(saving)"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
