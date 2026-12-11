// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import XCTest

/// Not a measurement: what saving battery says in Settings, for looking at:
/// saving and not, light and dark, and at a large text size. With `POWER_SHOTS` set to a folder (as
/// `TEST_RUNNER_POWER_SHOTS` for xcodebuild), the pictures land there too.
final class PowerShots: XCTestCase {
    @MainActor func testShots() async throws {
        for look in ["light", "dark"] {
            for saving in [true, false] {
                try await shoot(look: look, saving: saving, large: false)
            }
        }
        try await shoot(look: "light", saving: true, large: true)
        try await shoot(look: "dark", saving: true, large: true)
    }

    @MainActor private func shoot(look: String, saving: Bool, large: Bool) async throws {
        let app = XCUIApplication()
        let name = "\(look)-\(saving ? "saving" : "not-saving")\(large ? "-large" : "")"
        app.launchArguments = ["-welcomed", "YES", "-bar.look", "glass", "-look", look,
                               "-FieldSeedTabs", "4", "-FieldPowerSaving", saving ? "YES" : "NO",
                               // Never told before, so the toast shows.
                               "-power.told", "NO"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
        app.launch()
        _ = try app.required("bar", timeout: 15)
        // The toast (a second in, for 1.7 s) is usually gone by the time
        // launch() hands over, so it's caught with simctl instead.
        try await Task.sleep(for: .seconds(2))
        app.element("bar.tabs").tap()
        try app.required("tabs.settings").tap()
        let settings = try app.required("settings")
        let note = app.element("settings.battery")
        for _ in 0..<8 where !(note.exists && note.isHittable && note.frame.maxY < settings.frame.maxY - 120) {
            settings.swipeUp(velocity: .slow)
        }
        try await Task.sleep(for: .seconds(1))
        save(app, "\(name)-settings")
        app.terminate()
    }

    @MainActor private func save(_ app: XCUIApplication, _ name: String) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["POWER_SHOTS"] {
            try? shot.pngRepresentation.write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }
    }
}
