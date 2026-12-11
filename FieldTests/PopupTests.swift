// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import Foundation
import Testing
import UIKit
import WebKit
@testable import Field

/// Windows a page opens for itself, against real pages: one opened on a tap
/// (a sign-in) is a tab tied to the page that opened it, so the two can talk
/// and it can close itself; one nobody tapped for stays shut.
@Suite(.serialized)
@MainActor struct PopupTests {
    /// A site with a sign-in button, and the provider's window it opens.
    static func server() async throws -> PrivateServer {
        try await PrivateServer.start { path, _ in
            if path.hasPrefix("/signin") {
                // Tells the page that opened it, then closes itself.
                return .init(body: """
                <!doctype html><title>Sign in</title><script>
                opener.postMessage({ signedIn: true, rtc: typeof RTCPeerConnection }, "*");
                window.close();
                </script>
                """)
            }
            if path.hasPrefix("/window") {
                return .init(body: "<!doctype html><title>Window</title><p>A window.</p>")
            }
            if path.hasPrefix("/untapped") {
                // Asks for a window as it loads, with nobody's tap.
                return .init(body: """
                <!doctype html><title>Untapped</title><script>
                window.popup = window.open("/window");
                window.tried = true;
                </script>
                """)
            }
            return .init(body: """
            <!doctype html><title>Site</title>
            <button id="signin" onclick="window.popup = window.open('/signin')">Sign in</button>
            <button id="window" onclick="window.popup = window.open('/window')">Open a window</button>
            <button id="blank" onclick="window.popup = window.open(''); window.popup.location = '/window'">Open a blank one</button>
            <button id="twice" onclick="window.open('/window'); window.popup = window.open('/window')">Open two</button>
            <button id="store" onclick="window.popup = window.open('https://apps.apple.com/app/id1')">The App Store</button>
            <script>addEventListener("message", e => { window.got = e.data; });</script>
            """)
        }
    }

    /// A set of tabs with the site open in the first, and what it's said.
    @MainActor final class Site {
        let tabs: Tabs
        let first: Tab
        var said: [String] = []
        private var loaded = false
        private var stage: Stage?
        private var window: UIWindow?

        /// `staged`: with the Stage that slides a new tab in, as in the app,
        /// in a window so the slide takes its time; without one, the list
        /// changes at once.
        init(_ tabs: Tabs, at url: URL, staged: Bool = false) async {
            self.tabs = tabs
            first = tabs.current
            tabs.started = true
            tabs.announce = { [weak self] in self?.said.append($0) }
            tabs.offer = { [weak self] text, _ in self?.said.append(text) }
            tabs.finished = { [weak self] _ in self?.loaded = true }
            if staged {
                let bar = BarState()
                let stage = Stage(tabs: tabs, bar: bar, scroller: Scroller(bar: bar))
                tabs.stage = stage
                self.stage = stage
                let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
                let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow()
                stage.frame = window.bounds
                window.addSubview(stage)
                window.isHidden = false
                self.window = window
            }
            first.load(url)
            first.build()
            _ = await PopupTests.eventually { self.loaded }
        }

        /// A tap on one of its buttons: WebKit runs a script the app asks
        /// for as it does a tap's.
        func tap(_ id: String) async throws {
            _ = try await first.web?.evaluateJavaScript("document.getElementById('\(id)').click(); true", contentWorld: .page)
        }

        func page(_ script: String, in tab: Tab? = nil) async throws -> Any? {
            try await (tab ?? first).web?.evaluateJavaScript(script, contentWorld: .page)
        }

        /// Asks until `script` gives something other than null.
        func poll(_ script: String) async throws -> Any? {
            for _ in 0..<100 {
                if let value = try await page(script), !(value is NSNull) { return value }
                try await Task.sleep(for: .milliseconds(50))
            }
            return nil
        }
    }

    static func everyday() -> Tabs {
        let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("PopupTests-\(UUID().uuidString)"))
        return Tabs(history: history, restoring: .init(), store: SessionStore(directory: nil), snapshots: Snapshots(directory: nil))
    }

    /// `count` tabs, the window among them with its page's title read.
    static func opened(_ tabs: Tabs, _ count: Int) async -> Bool {
        await eventually { tabs.all.count == count && tabs.all.contains { $0.title == "Window" } }
    }

    static func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    /// A tapped window is a tab beside the page that opened it, and the one
    /// shown; the page gets the window it asked for.
    @Test func aTappedWindowIsATabBesideItsPage() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        let tabs = site.tabs
        tabs.newTab()
        tabs.select(site.first)
        try await site.tap("window")
        try #require(await Self.opened(tabs, 3))
        #expect(tabs.all[0] === site.first)
        #expect(tabs.all[1].title == "Window")
        #expect(tabs.all[1].url == server.url.appending(path: "window"))
        #expect(tabs.all[1].opener === site.first)
        #expect(tabs.current === tabs.all[1])
        #expect(try await site.page("!!window.popup && !window.popup.closed") as? Bool == true)
        #expect(site.said.isEmpty)
    }

    /// The sign-in: the window tells the page that opened it, closes itself,
    /// and the page that opened it is back on screen.
    @Test func aSignInWindowAnswersAndClosesItself() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        let tabs = site.tabs
        tabs.newTab()
        tabs.select(site.first)
        try await site.tap("signin")
        #expect(try await site.poll("window.got ? window.got.signedIn : null") as? Bool == true)
        #expect(await Self.eventually { tabs.all.count == 2 })
        #expect(tabs.current === site.first)
        #expect(try await site.page("!!window.popup && window.popup.closed") as? Bool == true)
        #expect(site.said.isEmpty)
    }

    /// A window opened empty and sent somewhere after, as sign-ins often are.
    @Test func aBlankWindowCanBeSentSomewhere() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        let tabs = site.tabs
        try await site.tap("blank")
        try #require(await Self.opened(tabs, 2))
        #expect(tabs.all[1].url == server.url.appending(path: "window"))
        #expect(site.said.isEmpty)
    }

    /// With nobody's tap, WebKit keeps the window shut itself
    /// (`javaScriptCanOpenWindowsAutomatically` is off): the page gets
    /// nothing, and Field isn't asked.
    @Test func aWindowNobodyTappedForStaysShut() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url.appending(path: "untapped"))
        #expect(try await site.poll("window.tried ? 1 : null") != nil)
        try await Task.sleep(for: .milliseconds(300))
        #expect(site.tabs.all.count == 1)
        #expect(site.said.isEmpty)
        #expect(try await site.page("window.popup === null") as? Bool == true)
    }

    /// One tap opens one window: the second finds the first on its way in
    /// (or, with nothing to slide, already the tab on screen), and is the
    /// toast.
    @Test(arguments: [true, false])
    func oneTapOpensOneWindow(staged: Bool) async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url, staged: staged)
        let tabs = site.tabs
        try await site.tap("twice")
        try #require(await Self.opened(tabs, 2))
        #expect(await Self.eventually { tabs.current === tabs.all[1] })
        #expect(site.said == ["Popup blocked."])
    }

    /// A page that isn't the one on screen gets the toast, as before.
    @Test func aPageOffScreenGetsTheToast() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        site.tabs.newTab()
        try await site.tap("window")
        try await Task.sleep(for: .milliseconds(300))
        #expect(site.tabs.all.count == 2)
        #expect(site.said == ["Popup blocked."])
        #expect(try await site.page("window.popup === null") as? Bool == true)
    }

    /// Slid in by the Stage, it lands as the tab on screen, and its own
    /// page can open another from there.
    @Test func aWindowSlidesInAndLands() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url, staged: true)
        let tabs = site.tabs
        try await site.tap("window")
        try #require(await Self.opened(tabs, 2))
        #expect(await Self.eventually { tabs.current === tabs.all[1] })
        #expect(tabs.arriving == nil)
        _ = try await site.page("window.open('/window'); true", in: tabs.all[1])
        #expect(await Self.eventually { tabs.all.count == 3 && tabs.current === tabs.all[2] })
        #expect(site.said.isEmpty)
    }

    /// A window that closes itself while still sliding in (you were signed
    /// in already) turns the slide back: its page stays on screen, not the
    /// tab after it.
    @Test func aWindowClosedOnItsWayInLeavesItsPageOnScreen() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url, staged: true)
        let tabs = site.tabs
        let other = tabs.newTab(server.url.appending(path: "window"))
        tabs.select(site.first)
        try await site.tap("signin")
        #expect(try await site.poll("window.got ? 1 : null") != nil)
        #expect(await Self.eventually { tabs.all.count == 2 })
        // Long enough for a slide to have landed somewhere.
        try await Task.sleep(for: .seconds(1))
        #expect(tabs.current === site.first)
        #expect(tabs.all[1] === other)
        // And its page can open the next one.
        try await site.tap("window")
        #expect(await Self.eventually { tabs.all.count == 3 && tabs.current === tabs.all[1] })
    }

    /// WebKit hands a window its opener's content controller, where the
    /// opener's handlers already are: adding Field's a second time would
    /// throw. The window's tab has a controller of its own, with Field's
    /// script and handler on it, and so can open a window in turn.
    @Test func aWindowHasItsOwnContentController() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        let tabs = site.tabs
        try await site.tap("window")
        try #require(await Self.opened(tabs, 2))
        let opener = try #require(site.first.web?.configuration.userContentController)
        let window = try #require(tabs.all[1].web?.configuration.userContentController)
        #expect(opener !== window)
        #expect(window.userScripts.count == opener.userScripts.count)
        // Field's handler answers in the window, in Field's world only.
        let handler = "typeof window.webkit?.messageHandlers?.firstPaint"
        #expect(try await tabs.all[1].web?.evaluateJavaScript(handler, contentWorld: Tab.world) as? String == "object")
        #expect(try await site.page(handler, in: tabs.all[1]) as? String == "undefined")
        // And from the window, another.
        _ = try await site.page("window.open('/window'); true", in: tabs.all[1])
        #expect(await Self.eventually { tabs.all.count == 3 && tabs.all[2].title == "Window" })
        #expect(site.said.isEmpty)
    }

    /// It's kept like any tab: there after a relaunch, asleep, with its
    /// address.
    @Test func aWindowIsKeptInTheSession() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        let tabs = site.tabs
        try await site.tap("window")
        try #require(await Self.opened(tabs, 2))
        let shape = tabs.shape
        #expect(shape.tabs.map(\.url) == [server.url.absoluteString, server.url.appending(path: "window").absoluteString])
        #expect(shape.tabs[1].title == "Window")
        #expect(shape.tabs[1].interactionState != nil)
        #expect(shape.active == 1)
        let again = Tabs(history: HistoryStore(directory: URL(filePath: "/dev/null"), seed: 0), restoring: shape,
                         store: SessionStore(directory: nil), snapshots: Snapshots(directory: nil))
        #expect(again.all[1].asleep)
        #expect(again.all[1].url == server.url.appending(path: "window"))
    }

    /// The page that opened a window stays awake while the window is,
    /// even when memory is short: asleep, it couldn't be answered.
    @Test func aPageStaysAwakeForItsWindow() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        let tabs = site.tabs
        #expect(!site.first.held)
        try await site.tap("window")
        try #require(await Self.opened(tabs, 2))
        #expect(site.first.held)
        #expect(!tabs.all[1].held)
        tabs.sleepIdle(.warning)
        try await Task.sleep(for: .milliseconds(300))
        #expect(site.first.web != nil)
        tabs.close(tabs.all[1])
        #expect(await Self.eventually { !site.first.held })
    }

    /// Closing a window's tab goes back to the page that opened it, not on
    /// to the next tab.
    @Test func closingAWindowGoesBackToItsPage() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        let tabs = site.tabs
        tabs.newTab()
        tabs.select(site.first)
        try await site.tap("window")
        try #require(await Self.opened(tabs, 3))
        #expect(tabs.current === tabs.all[1])
        tabs.close(tabs.all[1])
        #expect(tabs.current === site.first)
    }

    /// Only a window a page opened closes itself: a tab you opened stays,
    /// whatever its page asks.
    @Test func aTabYouOpenedDoesntCloseItself() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        site.tabs.newTab()
        site.tabs.select(site.first)
        _ = try await site.page("window.close(); true")
        try await Task.sleep(for: .milliseconds(300))
        #expect(site.tabs.all.count == 2)
        #expect(site.first.web != nil)
    }

    /// A window headed for the App Store is stopped before it's a tab.
    @Test func aWindowCantJumpToTheAppStore() async throws {
        if Guarded.current == nil {
            Guarded.current = Guard(rules: await Task.detached { GuardRules.bundled }.value)
        }
        let server = try await Self.server()
        defer { server.stop() }
        let site = await Site(Self.everyday(), at: server.url)
        try await site.tap("store")
        #expect(await Self.eventually { site.said.contains("Stopped a jump to the App Store.") })
        #expect(site.tabs.all.count == 1)
    }

    // MARK: - Private

    /// A private page's window is a private tab in the same session: its
    /// store, its hardening, and Private's delegate in front.
    @Test func aPrivateWindowIsPrivate() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let space = PrivateSpace()
        let site = await Site(space.open(), at: server.url)
        let tabs = site.tabs
        try await site.tap("window")
        try #require(await Self.opened(tabs, 2))
        let window = tabs.all[1]
        #expect(window.space === space)
        #expect(window.web?.configuration.websiteDataStore === space.dataStore)
        #expect(window.web?.configuration.websiteDataStore.isPersistent == false)
        #expect(window.web?.uiDelegate is PrivateUIDelegate)
        #expect(window.web?.configuration.allowsPictureInPictureMediaPlayback == false)
        #expect(try await site.page("typeof RTCPeerConnection", in: window) as? String == "undefined")
    }

    /// Private's delegate passes the window's closing on to its tab, and
    /// the window was hardened from its first script.
    @Test func aPrivateSignInAnswersAndClosesItself() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let space = PrivateSpace()
        let site = await Site(space.open(), at: server.url)
        let tabs = site.tabs
        try await site.tap("signin")
        #expect(try await site.poll("window.got ? window.got.rtc : null") as? String == "undefined")
        #expect(await Self.eventually { tabs.all.count == 1 })
        #expect(tabs.current === site.first)
    }
}
