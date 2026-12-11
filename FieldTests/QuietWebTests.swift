// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
import UIKit
import WebKit
@testable import Field

/// Quiet against real pages in real tabs, each with a Quiet of its own so
/// no other test's pages go quiet: nothing plays by itself, a confirm is
/// answered Cancel, the "Popup blocked" toast stays away, and a cookie
/// banner is hidden by the shipped list. All of it comes back once it's off.
@Suite(.serialized)
@MainActor struct QuietWebTests {
    private let suite = "QuietWebTests-\(UUID().uuidString)"

    private func quiet(_ on: Bool) -> Quiet {
        let quiet = Quiet(defaults: UserDefaults(suiteName: suite)!)
        quiet.setOn(on)
        return quiet
    }

    private func clean() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    /// A second of silence, as a WAV: something real to play.
    nonisolated static let silence: String = {
        let rate = 8000, samples = [UInt8](repeating: 128, count: 8000)
        func le(_ value: Int, _ bytes: Int) -> [UInt8] { (0..<bytes).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        let header: [UInt8] = Array("RIFF".utf8) + le(36 + samples.count, 4) + Array("WAVEfmt ".utf8)
            + le(16, 4) + le(1, 2) + le(1, 2) + le(rate, 4) + le(rate, 4) + le(1, 2) + le(8, 2)
            + Array("data".utf8) + le(samples.count, 4)
        return "data:audio/wav;base64," + Data(header + samples).base64EncodedString()
    }()

    static func server() async throws -> PrivateServer {
        try await PrivateServer.start { path, _ in
            if path.hasPrefix("/play") {
                // Starts itself twice over: the attribute, and a script. Muted,
                // which WebKit lets start without a tap unless Quiet stops it.
                let muted = path.hasPrefix("/play-muted") ? "muted" : ""
                return .init(body: """
                <!doctype html><title>Plays</title>
                <audio id="sound" \(muted) loop autoplay src="\(silence)"></audio>
                <script>addEventListener("load", () => document.getElementById("sound").play().catch(() => {}));</script>
                """)
            }
            if path.hasPrefix("/window") {
                return .init(body: "<!doctype html><title>Window</title><p>A window.</p>")
            }
            if path.hasPrefix("/banner") {
                return .init(body: """
                <!doctype html><title>Banner</title>
                <div id="onetrust-consent-sdk"><div id="onetrust-banner-sdk">We use cookies. <button>Accept all</button></div></div>
                <p id="article">The article.</p>
                """)
            }
            return .init(body: """
            <!doctype html><title>Site</title>
            <button id="twice" onclick="window.open('/window'); window.open('/window')">Open two</button>
            """)
        }
    }

    private func tabs() -> Tabs {
        let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("QuietWebTests-\(UUID().uuidString)"))
        return Tabs(history: history, restoring: .init(), store: SessionStore(directory: nil), snapshots: Snapshots(directory: nil))
    }

    /// A tab of its own, built with `quiet`, at `url` once it's loaded.
    private func tab(_ quiet: Quiet, at url: URL) async throws -> Tab {
        let tabs = tabs()
        let tab = tabs.current
        var loaded = false
        tab.quiet = quiet
        tab.finished = { _ in loaded = true }
        tab.load(url)
        tab.build()
        try #require(await PopupTests.eventually { loaded })
        tab.visible = true
        return tab
    }

    private func paused(_ tab: Tab) async throws -> Bool? {
        try await tab.web?.evaluateJavaScript("document.getElementById('sound').paused", contentWorld: .page) as? Bool
    }

    /// Whether the sound stays where it is for a moment: it's had time to
    /// start, and the script time to stop it.
    private func settles(_ tab: Tab, paused expected: Bool) async throws -> Bool {
        try await Task.sleep(for: .milliseconds(400))
        return try await paused(tab) == expected
    }

    @Test func nothingPlaysByItselfWhileQuietIsOn() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let quiet = quiet(true)
        let tab = try await tab(quiet, at: server.url.appending(path: "play"))
        #expect(tab.web?.configuration.mediaTypesRequiringUserActionForPlayback == .all)
        #expect(try await settles(tab, paused: true))

        // Off: a new tab plays as before.
        quiet.setOn(false)
        let after = try await self.tab(quiet, at: server.url.appending(path: "play-muted"))
        #expect(after.web?.configuration.mediaTypesRequiringUserActionForPlayback == .audio)
        #expect(try await settles(after, paused: false))
    }

    /// A tab already playing when Quiet comes on is stopped, and a site
    /// left out of it is left alone.
    @Test func anOpenTabIsQuietedAtOnce() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let quiet = quiet(false)
        let tab = try await tab(quiet, at: server.url.appending(path: "play-muted"))
        #expect(try await settles(tab, paused: false))
        quiet.setOn(true)
        #expect(try await settles(tab, paused: true))

        // A page that starts its sound again, on a site left out: it plays.
        quiet.set(false, for: tab.url, in: nil)
        #expect(!quiet.isOn(for: tab.url, in: nil))
        _ = try await tab.web?.evaluateJavaScript(
            "setTimeout(() => document.getElementById('sound').play(), 1500); true", contentWorld: .page
        )
        try await Task.sleep(for: .milliseconds(1500))
        #expect(try await settles(tab, paused: false))
    }

    /// A tap still plays: Quiet only holds what starts by itself.
    @Test func aTapStillPlays() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = try await tab(quiet(true), at: server.url.appending(path: "play"))
        #expect(try await settles(tab, paused: true))
        // A script the app runs counts as a tap, as it does for PopupTests.
        _ = try await tab.web?.evaluateJavaScript("document.getElementById('sound').play(); true", contentWorld: .page)
        #expect(try await settles(tab, paused: false))
    }

    @Test func aConfirmIsAnsweredCancel() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        var shown = 0
        PagePrompts.presenter = { _, _, answer in
            shown += 1
            answer(.ok())
            return true
        }
        let quiet = quiet(true)
        let tab = try await tab(quiet, at: server.url)
        let ask = "confirm('Leave this page?')"
        #expect(try await tab.web?.evaluateJavaScript(ask, contentWorld: .page) as? Bool == false)
        #expect(shown == 0)

        quiet.setOn(false)
        #expect(try await tab.web?.evaluateJavaScript(ask, contentWorld: .page) as? Bool == true)
        #expect(shown == 1)
        PagePrompts.presenter = PageAlerts.present
    }

    @Test func thePopupToastIsHeldBack() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        for on in [true, false] {
            let tabs = tabs()
            tabs.current.quiet = quiet(on)
            let site = await PopupTests.Site(tabs, at: server.url)
            try await site.tap("twice")
            #expect(await PopupTests.opened(tabs, 2))
            try await Task.sleep(for: .milliseconds(200))
            #expect(site.said == (on ? [] : ["Popup blocked."]), "Quiet \(on ? "on" : "off")")
        }
    }

    /// Quiet coming on over a page with a banner: the big consent tools'
    /// banners go at once, by name, and the page scrolls again.
    @Test func aBannerOnTheOpenPageGoesAtOnce() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let quiet = quiet(false)
        let tab = try await tab(quiet, at: server.url.appending(path: "banner"))
        let banner = "getComputedStyle(document.getElementById('onetrust-consent-sdk')).display"
        let locked = "document.documentElement.classList.add('sp-message-open'); getComputedStyle(document.documentElement).overflow"
        #expect(try await tab.web?.evaluateJavaScript(banner, contentWorld: .page) as? String == "block")
        _ = try await tab.web?.evaluateJavaScript(
            "const s = document.createElement('style'); s.textContent = 'html.sp-message-open { overflow: hidden }'; document.head.append(s); true",
            contentWorld: .page)
        #expect(try await tab.web?.evaluateJavaScript(locked, contentWorld: .page) as? String == "hidden")
        quiet.setOn(true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await tab.web?.evaluateJavaScript(banner, contentWorld: .page) as? String == "none")
        #expect(try await tab.web?.evaluateJavaScript(locked, contentWorld: .page) as? String == "auto")
        quiet.setOn(false)
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await tab.web?.evaluateJavaScript(banner, contentWorld: .page) as? String == "block")
    }

    @Test func aSiteLeftOutIsKeptAndPutBack() {
        defer { clean() }
        let quiet = quiet(true)
        let url = URL(string: "https://example.com/call")
        #expect(quiet.isOn(for: url, in: nil))
        quiet.set(false, for: url, in: nil)
        #expect(!quiet.isOn(for: url, in: nil))
        #expect(quiet.sitesOff == ["example.com"])
        quiet.restore("example.com")
        #expect(quiet.sitesOff.isEmpty)
    }

    // MARK: - cookie banners

    private var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
    }

    /// The shipped cookie list alone, compiled into a store of its own.
    private func cookieList() async throws -> ContentBlocking {
        let shipped = try #require(BlockingManifest.bundled())
        let list = try #require(shipped.quiet.first, "the manifest has no Quiet list")
        let directory = root.appendingPathComponent("lists", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent(list.file).deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: shipped.directory!.appendingPathComponent(list.file),
                                         to: directory.appendingPathComponent(list.file))
        let manifest = #"{"lists":[],"quiet":[{"name":"\#(list.name)","file":"\#(list.file)","rules":\#(list.rules),"sha256":"\#(list.sha256)"}]}"#
        let url = directory.appendingPathComponent("blocking-manifest.json")
        try Data(manifest.utf8).write(to: url)
        let blocking = ContentBlocking(manifest: url, store: root.appendingPathComponent("store", isDirectory: true),
                                       defaults: UserDefaults(suiteName: suite)!, idle: .zero)
        let start = ContinuousClock.now
        blocking.prepare()
        await blocking.preparing?.value
        print("QuietWebTests: compiled \(list.name), \(list.rules) rules, in \(ContinuousClock.now - start)")
        #expect(blocking.ready)
        return blocking
    }

    private func shown(_ page: PrivatePage, _ id: String) async throws -> Bool {
        try await page.page("getComputedStyle(document.getElementById('\(id)')).display !== 'none'") as? Bool == true
    }

    @Test func aCookieBannerIsHiddenWhileQuietIsOn() async throws {
        defer {
            clean()
            try? FileManager.default.removeItem(at: root)
        }
        let server = try await Self.server()
        defer { server.stop() }
        let blocking = try await cookieList()
        let page = PrivatePage(WKWebViewConfiguration())
        let controller = page.web.configuration.userContentController
        let url = server.url.appending(path: "banner")

        blocking.apply(to: controller, host: url.host(), quiet: true)
        try await page.open(url)
        #expect(try await !shown(page, "onetrust-banner-sdk"))
        #expect(try await shown(page, "article"))

        // Off: the list stays on the page that's there, and goes from the next.
        blocking.setQuiet(false, on: controller)
        try await page.open(url)
        #expect(try await shown(page, "onetrust-banner-sdk"))
        blocking.setQuiet(true, on: controller)
        try await page.open(url)
        #expect(try await !shown(page, "onetrust-banner-sdk"))

        // And a page loaded with it off has its banner.
        blocking.apply(to: controller, host: url.host(), quiet: false)
        try await page.open(url)
        #expect(try await shown(page, "onetrust-banner-sdk"))
    }
}
