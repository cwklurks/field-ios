// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import XCTest

extension Article {
    /// A consent banner the way OneTrust draws one: fixed to the bottom,
    /// over the page, with its buttons. Quiet hides it by its container's id.
    static let consentBanner = """
    <div id="onetrust-consent-sdk"><div id="onetrust-banner-sdk" style="position:fixed;left:0;right:0;bottom:0;
      z-index:9999;background:#fff;color:#222;padding:20px 20px 120px;box-shadow:0 -4px 24px rgba(0,0,0,.18);
      font:15px/1.45 -apple-system,sans-serif">
      <p style="margin:0 0 14px"><b>We value your privacy.</b> We and our 847 partners use cookies to
      personalise content and ads, and to analyse our traffic.</p>
      <button style="width:100%;padding:12px;margin-bottom:8px;border:0;border-radius:6px;background:#1f5fbf;
        color:#fff;font-size:16px">Accept All Cookies</button>
      <button style="width:100%;padding:12px;border:1px solid #1f5fbf;border-radius:6px;background:#fff;
        color:#1f5fbf;font-size:16px">Cookie Settings</button>
    </div></div>
    """
}

/// Quiet, looked at: a page with a cookie banner, the address menu with
/// Quiet off, Quiet coming on (the banner goes, the mark comes, the toast
/// says so), the menu with Quiet on, a site left out, and Settings › Quiet
/// listing it. Run it in light, dark and with large text; the screenshots
/// are the point (QUIET_SHOTS saves copies there too).
final class QuietTour: XCTestCase {
    @MainActor func testQuiet() async throws {
        let fixture = await Fixture.start()
        defer { fixture.stop() }
        let consent = URL(string: fixture.url.absoluteString.replacingOccurrences(of: "/article", with: "/consent"))!
        let app = Harness.app(open: consent)
        // Off at launch, whatever an earlier run left: the argument domain
        // has a string here, which isn't Quiet's data, so it reads as off.
        app.launchArguments += ["-quiet", "off"]
        if let size = ProcessInfo.processInfo.environment["QUIET_TEXT_SIZE"] {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        }
        app.launch()
        _ = try app.required("page", timeout: 15)
        try await Task.sleep(for: .seconds(2))
        attach(app, "1 banner, Quiet off")

        let address = app.element("bar.address")
        // Quiet is in More, beside the blocker. With large text the menu
        // scrolls, and More is at its far end.
        let menu = app.collectionViews.firstMatch
        let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "More")).firstMatch
        address.press(forDuration: 0.8)
        for _ in 0..<4 where !more.exists || !more.isHittable { menu.swipeDown(velocity: .slow) }
        more.tap()
        let quiet = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Turn On Quiet")).firstMatch
        XCTAssertTrue(quiet.waitForExistence(timeout: 3), "no Quiet in the address menu")
        attach(app, "2 menu, Quiet off")
        quiet.tap()
        try await Task.sleep(for: .seconds(0.6))
        attach(app, "3 Quiet on: banner gone, mark, toast")

        try await Task.sleep(for: .seconds(2))
        address.press(forDuration: 0.8)
        for _ in 0..<4 where !more.exists || !more.isHittable { menu.swipeDown(velocity: .slow) }
        XCTAssertTrue(more.waitForExistence(timeout: 3))
        more.tap()
        let thisSite = app.buttons["Turn Off Quiet on 127.0.0.1"]
        XCTAssertTrue(thisSite.waitForExistence(timeout: 3), "no per-site switch")
        attach(app, "4 menu, Quiet on")
        thisSite.tap()
        try await Task.sleep(for: .seconds(1.2))
        attach(app, "5 off on this site, reloaded")

        app.element("bar.tabs").tap()
        let gear = try app.required("tabs.settings")
        try await Task.sleep(for: .seconds(1.2))
        gear.tap()
        XCTAssertTrue(app.element("settings").waitForExistence(timeout: 3))
        let section = app.element("settings.quiet")
        for _ in 0..<6 where !section.isHittable { app.element("settings").swipeUp(velocity: .slow) }
        try await Task.sleep(for: .seconds(0.8))
        attach(app, "6 Settings, Quiet")
    }

    @MainActor private func attach(_ app: XCUIApplication, _ name: String) {
        let screenshot = app.screenshot()
        let shot = XCTAttachment(screenshot: screenshot)
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        if let folder = ProcessInfo.processInfo.environment["QUIET_SHOTS"] {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }
    }
}
