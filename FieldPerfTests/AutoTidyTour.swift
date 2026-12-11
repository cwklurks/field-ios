import XCTest

/// Not a measurement: automatic Tidy as a person meets it, in light, dark
/// and at the largest text the ramp grows to, with a picture of each state
/// kept. On the simulator the model can't run, so the offer is the rules'.
///
/// `TEST_RUNNER_AUTOTIDY_SHOTS=<folder>` also writes the pictures there.
final class AutoTidyTour: XCTestCase {
    private var server: CriticServer!

    override func setUp() async throws {
        server = try await CriticServer.start()
    }

    override func tearDown() async throws {
        server?.stop()
    }

    /// A look, and the launch arguments that give it.
    private static let looks: [(name: String, arguments: [String])] = [
        ("light", ["-look", "light"]),
        ("dark", ["-look", "dark"]),
        ("large", ["-look", "light", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]),
    ]

    /// The switch is pinned on, and nothing an earlier run turned down is
    /// remembered. Settings can't change what the arguments pin, so its
    /// test leaves the switch out.
    @MainActor private func launch(_ look: [String], _ extra: [String] = ["-tidy.auto", "YES"], open path: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-welcomed", "YES", "-bar.look", "glass", "-FieldSeedTidy", "YES",
                               "-tidy.auto.hands", "()", "-tidy.auto.rest", "0",
                               "-FieldOpen", server.url(path).absoluteString] + look + extra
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
        guard let folder = ProcessInfo.processInfo.environment["AUTOTIDY_SHOTS"] else { return }
        try? screenshot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }

    /// 1: the grid's offer of a group, its preview, Apply and the Undo toast.
    @MainActor func testOffer() async throws {
        for look in Self.looks {
            let app = launch(look.arguments, open: "/article")
            _ = app.element("page").waitForExistence(timeout: 10)
            try await pause(4)
            app.element("bar.tabs").tap()
            let review = app.element("offer.review")
            XCTAssert(review.waitForExistence(timeout: 5), "no offer")
            try await pause(1.5)
            shot(app, "offer-\(look.name)")
            review.tap()
            let apply = app.element("tidy.apply")
            XCTAssert(apply.waitForExistence(timeout: 5), "no preview")
            try await pause(1.5)
            shot(app, "offer-review-\(look.name)")
            apply.tap()
            XCTAssert(app.element("toast.offer").waitForExistence(timeout: 3), "no Undo")
            try await pause(0.8)
            shot(app, "offer-applied-\(look.name)")
            XCTAssertFalse(app.element("offer.review").exists, "the offer outlived its Apply")
            app.terminate()
        }
    }

    /// 2: Not now. The offer goes, and what was waiting behind it shows.
    @MainActor func testNotNow() async throws {
        let app = launch(Self.looks[0].arguments, open: "/article")
        _ = app.element("page").waitForExistence(timeout: 10)
        try await pause(4)
        app.element("bar.tabs").tap()
        let dismiss = app.element("offer.dismiss")
        XCTAssert(dismiss.waitForExistence(timeout: 5), "no offer")
        dismiss.tap()
        try await pause(1.5)
        XCTAssertFalse(app.element("offer.review").exists, "the offer stayed")
        shot(app, "offer-dismissed-light")
    }

    /// 3: a page that belongs to a group joins it as it settles, and says so.
    @MainActor func testPlaced() async throws {
        for look in Self.looks {
            let app = launch(look.arguments, ["-tidy.auto", "YES", "-FieldSeedGroup", "Lisbon trip"], open: "/article")
            _ = app.element("bar.tabs").waitForExistence(timeout: 10)
            try await pause(4)
            app.element("bar.tabs").tap()
            try await pause(1.5)
            shot(app, "placed-before-\(look.name)")
            app.element("tabs.new").tap()
            try await pause(1.5)
            let field = app.element("field")
            if !field.exists { _ = app.openField() }
            field.typeText(server.url("/page/2").absoluteString + "\n")
            let undo = app.element("toast.offer")
            XCTAssert(undo.waitForExistence(timeout: 15), "no toast")
            try await pause(0.6)
            shot(app, "placed-\(look.name)")
            try await pause(4)
            app.element("bar.tabs").tap()
            try await pause(2)
            shot(app, "placed-grid-\(look.name)")
            app.terminate()
        }
    }

    /// 4: the same page opened in a second tab: the toast, and Close the other.
    @MainActor func testOpenTwice() async throws {
        for look in Self.looks {
            let app = launch(look.arguments, open: "/page/1")
            _ = app.element("bar.tabs").waitForExistence(timeout: 10)
            try await pause(4)
            app.element("bar.tabs").tap()
            try await pause(1.5)
            app.element("tabs.new").tap()
            try await pause(1.5)
            let field = app.element("field")
            if !field.exists { _ = app.openField() }
            field.typeText(server.url("/page/1").absoluteString + "\n")
            let close = app.element("toast.offer")
            XCTAssert(close.waitForExistence(timeout: 15), "no toast")
            try await pause(0.6)
            shot(app, "twice-\(look.name)")
            close.tap()
            try await pause(1)
            shot(app, "twice-closed-\(look.name)")
            app.terminate()
        }
    }

    /// 5: Settings' section, on and off.
    @MainActor func testSettings() async throws {
        for look in Self.looks {
            let app = launch(look.arguments, [], open: "/article")
            try app.required("bar.tabs", timeout: 10).tap()
            try await pause(1.5)
            try app.required("tabs.settings").tap()
            let settings = try app.required("settings")
            let section = app.element("settings.autoTidy")
            for _ in 0..<6 where !section.isHittable { settings.swipeUp(velocity: .slow) }
            try await pause(1)
            shot(app, "settings-\(look.name)")
            section.buttons["Off"].firstMatch.tap()
            try await pause(1)
            shot(app, "settings-off-\(look.name)")
            section.buttons["On"].firstMatch.tap()
            app.terminate()
        }
    }
}
