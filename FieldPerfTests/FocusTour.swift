// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import XCTest

/// Not a measurement: Focus from start to summary at a pace a recording can
/// follow, with a screenshot kept at each step. It browses real sites, so
/// it needs the internet. `TEST_RUNNER_FOCUS_SHOTS=<folder>` also writes
/// the screenshots there, named with `TEST_RUNNER_FOCUS_TAG` (light, dark).
final class FocusTour: XCTestCase {
    private let goal = "Finish the chem lab report"
    private let reading = "https://en.wikipedia.org/wiki/Titration"

    @MainActor private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-welcomed", "YES", "-bar.look", "glass"] + extra
        app.launch()
        return app
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["FOCUS_SHOTS"] else { return }
        let tag = environment["FOCUS_TAG"].map { "-\($0)" } ?? ""
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)\(tag).png"))
    }

    /// The address's long press, held again if the menu didn't come up
    /// (a page still settling can take the first).
    @MainActor private func menu(_ app: XCUIApplication, showing id: String, or other: String? = nil) throws {
        let address = try app.required("bar.address", timeout: 10)
        let up = { app.buttons[id].exists || other.map { app.buttons[$0].exists } == true }
        for _ in 0..<3 where !up() {
            address.press(forDuration: 0.8)
            _ = app.buttons[id].waitForExistence(timeout: 2)
        }
        XCTAssert(up(), "no \(id) in the menu")
    }

    @MainActor private func go(_ app: XCUIApplication, to address: String) async throws {
        _ = app.openField()
        app.typeText(address + "\n")
        try await pause(6)
    }

    /// A session from the address's long press: the goal, a page that can
    /// wait put off and brought back, another opened anyway, and the summary.
    @MainActor func testSession() async throws {
        let app = launch(["-FieldOpen", reading])
        try await pause(5)
        // A session an earlier run left going is ended first.
        try menu(app, showing: "focus.menu.start", or: "focus.menu.end")
        if app.buttons["focus.menu.end"].exists {
            app.buttons["focus.menu.end"].tap()
            try app.required("focus.report.done").tap()
            try await pause(1.5)
            try menu(app, showing: "focus.menu.start")
        }
        try await pause(1)
        shot(app, "01-menu")
        app.buttons["focus.menu.start"].tap()
        XCTAssert(app.element("focus.start.goal").waitForExistence(timeout: 4), "no start sheet")
        try await pause(1.2)
        shot(app, "02-start-empty")

        // Nothing typed: refused with a shake, and the field keeps the keyboard.
        app.element("focus.start.go").tap()
        try await pause(0.15)
        shot(app, "03-start-refused")
        try await pause(1)
        app.typeText(goal)
        app.buttons["50 min"].firstMatch.tap()
        try await pause(0.6)
        shot(app, "04-start-ready")
        app.buttons["25 min"].firstMatch.tap()
        app.element("focus.start.go").tap()
        try await pause(1.5)
        shot(app, "05-running")

        // A feed: asked whether it can wait.
        try await go(app, to: "youtube.com")
        XCTAssert(app.element("focus.prompt").waitForExistence(timeout: 10), "the feed didn't ask")
        try await pause(0.8)
        shot(app, "06-prompt")
        app.element("focus.prompt.save").tap()
        try await pause(0.9)
        shot(app, "07-saved-for-later")
        // Undo brings it back, by choice now: it isn't asked about again.
        app.element("toast.offer").tap()
        try await pause(5)
        XCTAssertFalse(app.element("focus.prompt").exists, "asked again after Undo")
        shot(app, "08-undone")

        // Another: opened anyway, and its site left alone after that.
        try await go(app, to: "reddit.com")
        XCTAssert(app.element("focus.prompt").waitForExistence(timeout: 10), "the second feed didn't ask")
        app.element("focus.prompt.open").tap()
        try await pause(1)
        shot(app, "09-opened-anyway")

        try menu(app, showing: "focus.menu.going")
        try await pause(1)
        shot(app, "10-menu-running")
        app.buttons["focus.menu.going"].tap()
        XCTAssert(app.element("focus.report.headline").waitForExistence(timeout: 4), "no report")
        try await pause(1.2)
        shot(app, "11-going")
        app.element("focus.report.end").tap()
        try await pause(1.2)
        shot(app, "12-ended")
        app.element("focus.report.done").tap()
        try await pause(1)
        shot(app, "13-after")
    }

    /// A session that ran its length, made up: the start sheet's way back
    /// to it, and the summary with its sites and its shelf.
    @MainActor func testSummary() async throws {
        let app = launch(["-FieldOpen", reading, "-FieldSeedFocus", "ended", "-FieldSeedSaved", "12"])
        try await pause(5)
        try menu(app, showing: "focus.menu.start")
        try await pause(1)
        app.buttons["focus.menu.start"].tap()
        XCTAssert(app.element("focus.start.last").waitForExistence(timeout: 4), "no last session")
        try await pause(1.2)
        shot(app, "20-start-with-last")
        app.element("focus.start.last").tap()
        XCTAssert(app.element("focus.report.headline").waitForExistence(timeout: 4), "no summary")
        try await pause(1.5)
        shot(app, "21-summary")
        app.element("focus.report.forget").tap()
        try await pause(1.2)
        shot(app, "22-forgotten")
    }

    /// One part way through, made up: the mark in the bar, the menu, and
    /// how it's going.
    @MainActor func testRunning() async throws {
        let app = launch(["-FieldOpen", reading, "-FieldSeedFocus", "running"])
        try await pause(5)
        shot(app, "30-running-bar")
        try menu(app, showing: "focus.menu.going")
        try await pause(1)
        shot(app, "31-running-menu")
        app.buttons["focus.menu.going"].tap()
        XCTAssert(app.element("focus.report.headline").waitForExistence(timeout: 4), "no report")
        try await pause(1.2)
        shot(app, "32-running-report")
    }
}
