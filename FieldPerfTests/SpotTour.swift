import XCTest

/// Not a measurement: the spot link and the closed tabs' cards, one test
/// each, at a pace a recording can follow. With TEST_RUNNER_SPOT_SHOTS set
/// to a folder, the screen is saved there at each step, under the name in
/// TEST_RUNNER_SPOT_LOOK (light, dark, large) so runs in each look sit
/// side by side.
final class SpotTour: XCTestCase {
    private var fixture: Fixture?

    override func setUp() async throws {
        fixture = await Fixture.start()
    }

    override func tearDown() async throws {
        fixture?.stop()
    }

    @MainActor private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-welcomed", "YES", "-bar.look", "glass", "-FieldTouchMarks", "YES"] + extra
        app.launch()
        return app
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    private func shoot(_ name: String) {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["SPOT_SHOTS"] else { return }
        let look = environment["SPOT_LOOK"] ?? "light"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(filePath: folder).appending(path: "\(name)-\(look).png"))
    }

    /// Down the page a few screens, at reading pace.
    @MainActor private func read(_ app: XCUIApplication, screens: Int) async throws {
        for _ in 0..<screens {
            app.swipeUp(velocity: 900)
            try await pause(0.9)
        }
        try await pause(1)
    }

    /// The bar, back from the pill it shrinks to as the page scrolls.
    @MainActor private func wholeBar(_ app: XCUIApplication) async throws -> XCUIElement {
        let tabs = app.element("bar.tabs")
        if !tabs.exists || !tabs.isHittable {
            app.element("bar.address").tap()
            try await pause(0.8)
        }
        return try app.required("bar.tabs")
    }

    /// The address, key by key on the keyboard on screen: `typeText` comes
    /// from a hardware keyboard, which takes that one away, and the field
    /// goes with it.
    @MainActor private func go(_ app: XCUIApplication, to url: URL) async throws {
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        var letters = true
        for character in "\(url.host() ?? ""):\(url.port ?? 80)\(url.path())" {
            if character.isLetter != letters {
                app.keys["more"].firstMatch.tap()
                letters = character.isLetter
            }
            app.keys[String(character)].firstMatch.tap()
        }
        app.keyboards.buttons.matching(NSPredicate(format: "identifier IN {'Go', 'Return'} OR label IN {'go', 'Go'}")).firstMatch.tap()
    }

    /// 1: part way down an article, the address held: Link to This Spot,
    /// copied, with the toast that says so; then shared.
    @MainActor func testLinkToThisSpot() async throws {
        let page = try XCTUnwrap(fixture).url
        let app = launch(["-FieldOpen", page.absoluteString])
        let address = try app.required("bar.address", timeout: 10)
        try await pause(3)
        try await read(app, screens: 3)
        shoot("1-page")
        address.press(forDuration: 0.8)
        try await pause(1)
        shoot("2-menu")
        app.buttons["Link to This Spot"].tap()
        try await pause(1)
        shoot("3-spot-menu")
        try app.required("spot.copy").tap()
        // The tap returns once the menu has gone, with the toast up.
        shoot("4-copied")
        try await pause(2)
        address.press(forDuration: 0.8)
        try await pause(1)
        app.buttons["Link to This Spot"].tap()
        try await pause(1)
        try app.required("spot.share").tap()
        try await pause(3)
        shoot("5-share")
    }

    /// 2: a link to words far down the page, opened cold: the page comes up
    /// there, with the words marked.
    @MainActor func testOpeningASpotLink() async throws {
        let page = try XCTUnwrap(fixture).url
        let link = page.absoluteString + "#:~:text=Nobody%20ever%20thanked%20me,when%20it%27s%20gone."
        let app = launch(["-FieldOpen", link])
        _ = try app.required("bar.address", timeout: 10)
        try await pause(4)
        shoot("6-opened-link")
    }

    /// 2b: the link Copy makes is for everything that was on screen, here
    /// two paragraphs: WebKit marks all of it.
    @MainActor func testOpeningAScreenfulLink() async throws {
        let page = try XCTUnwrap(fixture).url
        let link = page.absoluteString + "#:~:text=The%20accounts%20of%20a%20hedge,rarely%20money%20for%20that."
        let app = launch(["-FieldOpen", link])
        _ = try app.required("bar.address", timeout: 10)
        try await pause(4)
        shoot("6b-opened-screenful")
    }

    /// 3: three tabs left at three places and closed; the tabs button held:
    /// Recently Closed, as cards; one tapped, and its page is back where it
    /// was left.
    @MainActor func testClosedTabsAsCards() async throws {
        let page = try XCTUnwrap(fixture).url
        let app = launch(["-FieldOpen", page.absoluteString])
        _ = try app.required("bar.tabs", timeout: 10)
        try await pause(3)
        try await read(app, screens: 2)
        for screens in [4, 7] {
            try await wholeBar(app).tap()
            try await pause(1.2)
            app.element("tabs.new").tap()
            try await pause(1.5)
            try await go(app, to: page)
            try await pause(3)
            try await read(app, screens: screens)
        }
        shoot("7-before-closing")
        try await wholeBar(app).tap()
        try await pause(1.5)
        shoot("8-grid")
        for _ in 0..<2 {
            try app.required("tabs.close.0").tap()
            try await pause(0.8)
        }
        try app.required("tabs.new").press(forDuration: 0.8)
        try await pause(1)
        shoot("9-grid-menu")
        app.buttons["Show All"].tap()
        XCTAssert(app.element("closed").waitForExistence(timeout: 5), "no Recently Closed sheet")
        try await pause(1.5)
        shoot("10-closed-from-grid")
        app.element("closed.done").tap()
        try await pause(1)
        try app.required("tabs.close.0").tap()
        try await pause(1)
        app.element("tabs.done").tap()
        try await pause(1.5)

        try await wholeBar(app).press(forDuration: 0.8)
        try await pause(1)
        shoot("11-tabs-menu")
        app.buttons["Recently Closed"].tap()
        XCTAssert(app.element("closed").waitForExistence(timeout: 5), "no Recently Closed sheet")
        try await pause(1.5)
        shoot("12-closed")
        try app.required("closed.card.1").tap()
        try await pause(0.4)
        shoot("13-reopening")
        try await pause(3)
        shoot("14-reopened")
    }
}
