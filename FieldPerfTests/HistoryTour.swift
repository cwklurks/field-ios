// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import XCTest

/// History from Settings, over the perf tests' made-up history (never
/// written to disk): the list by day, a search, and a page opened in the
/// tab on screen, Settings and History going as it does.
final class HistoryTour: XCTestCase {
    @MainActor func testOpenAPageFromHistory() async throws {
        let fixture = await Fixture.start()
        defer { fixture.stop() }
        let app = Harness.app(open: fixture.url)
        app.launchArguments += ["-FieldSeedTabs", "3", "-FieldSeedHistory", "2000"]
        app.launch()
        _ = try app.required("page", timeout: 15)
        try await Task.sleep(for: .seconds(1.5))
        app.element("bar.tabs").tap()
        let gear = try app.required("tabs.settings")
        try await Task.sleep(for: .seconds(1.2))
        gear.tap()
        XCTAssertTrue(app.element("settings").waitForExistence(timeout: 3))
        let row = app.element("settings.history")
        for _ in 0..<4 where !row.isHittable { app.element("settings").swipeUp() }
        attach(app, "History in Settings")
        row.tap()

        XCTAssertTrue(app.element("history").waitForExistence(timeout: 3), "History didn't open")
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 3), "no Today heading")
        try await Task.sleep(for: .seconds(0.5))
        attach(app, "History")

        let search = app.element("history.search")
        search.tap()
        search.typeText("weather")
        let first = app.element("history.list").buttons.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 3), "nothing matched")
        attach(app, "History searched")
        first.tap()

        XCTAssertTrue(app.element("history").waitForNonExistence(timeout: 3), "History stayed")
        XCTAssertTrue(app.element("settings").waitForNonExistence(timeout: 3), "Settings stayed")
        XCTAssertTrue(app.element("tabs.grid").waitForNonExistence(timeout: 3), "the grid stayed")
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
