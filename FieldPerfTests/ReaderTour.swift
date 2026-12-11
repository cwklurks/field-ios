import XCTest

/// Not a measurement: Reader, opened from the address's long press over the
/// fixture's long article, with a picture at each step for a person to look
/// at, in light, in dark and at a large text size.
final class ReaderTour: XCTestCase {
    @MainActor func testLight() async throws {
        try await tour(look: "light", name: "light")
    }

    @MainActor func testDark() async throws {
        try await tour(look: "dark", name: "dark")
    }

    @MainActor func testLargeType() async throws {
        try await tour(look: "light", name: "large", extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
    }

    @MainActor private func tour(look: String, name: String, extra: [String] = []) async throws {
        let fixture = await Fixture.start()
        defer { fixture.stop() }
        let app = Harness.app(open: fixture.url)
        app.launchArguments += ["-look", look] + extra
        app.launch()
        _ = try app.required("page", timeout: 15)
        try await pause(2.5)
        attach(app, "\(name) 1 page")

        try app.required("bar.address").press(forDuration: 0.8)
        try await pause(1)
        attach(app, "\(name) 2 menu")
        // The menu's item, not the bar's mark, which has the same name.
        let show = app.buttons.matching(NSPredicate(format: "label == 'Show Reader' AND identifier != 'bar.reader'")).firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: 3), "Reader isn't offered")
        show.tap()
        let reader = app.element("reader")
        XCTAssertTrue(reader.waitForExistence(timeout: 3), "Reader didn't open")
        try await pause(1.5)
        attach(app, "\(name) 3 reader")

        scroll(app, times: 2)
        try await pause(1)
        attach(app, "\(name) 4 scrolled")
        // Back up a little: the pill comes back.
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        high.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)),
                   withVelocity: 300, thenHoldForDuration: 0.3)
        try await pause(1)
        attach(app, "\(name) 5 pill back")

        guard name != "large" else { return close(app) }
        app.element("reader.style").tap()
        try await pause(1)
        attach(app, "\(name) 6 style menu")
        app.buttons["Larger"].tap()
        app.buttons["Larger"].tap()
        try await pause(0.6)
        attach(app, "\(name) 7 larger")
        app.buttons["Paper"].tap()
        try await pause(0.6)
        attach(app, "\(name) 8 paper")
        app.buttons["Night"].tap()
        app.buttons["Sans Serif"].tap()
        try await pause(0.6)
        attach(app, "\(name) 9 night sans")
        // Back to how it was, for the next run.
        app.buttons["Match Field"].tap()
        app.buttons["Serif"].tap()
        app.buttons["Smaller"].tap()
        app.buttons["Smaller"].tap()
        try await pause(0.4)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        try await pause(0.8)
        attach(app, "\(name) 10 restored")
        close(app)
    }

    /// Closed, the page is where it was; the bar's mark opens Reader again
    /// where you left it.
    @MainActor private func close(_ app: XCUIApplication) {
        app.element("reader.close").tap()
        XCTAssertTrue(app.element("reader").waitForNonExistence(timeout: 3), "Reader didn't close")
        attach(app, "page after Reader")
        let mark = app.element("bar.reader")
        XCTAssertTrue(mark.waitForExistence(timeout: 2), "no Reader mark in the bar")
        mark.tap()
        XCTAssertTrue(app.element("reader").waitForExistence(timeout: 3), "the mark didn't open Reader")
        Thread.sleep(forTimeInterval: 1.2)
        attach(app, "reopened where it was")
        app.element("reader.close").tap()
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    @MainActor private func scroll(_ app: XCUIApplication, times: Int) {
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        for _ in 0..<times { low.press(forDuration: 0.05, thenDragTo: high, withVelocity: 600, thenHoldForDuration: 0.3) }
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
