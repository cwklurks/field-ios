import FieldKit
import Foundation
import Testing
import UIKit
import WebKit
@testable import Field

/// Checking a link from its long-press menu: a real throwaway web view
/// against pages served on loopback, read into a verdict, with nothing
/// left in the everyday store.
@MainActor @Suite(.serialized) struct LinkCheckTests {
    nonisolated static let bigScript = "/*" + String(repeating: "field ", count: 1_100_000) + "*/"

    /// One page per fixture, by path.
    static func serve() async throws -> PrivateServer {
        try await PrivateServer.start { path, _ in
            switch path {
            case "/paywall":
                return .init(body: """
                    <title>A story</title>
                    <script type="application/ld+json">
                    {"@context":"https://schema.org","@type":"NewsArticle","headline":"A story","isAccessibleForFree":false,
                     "hasPart":{"@type":"WebPageElement","isAccessibleForFree":false,"cssSelector":".locked"}}
                    </script>
                    <article><p>The first paragraph, and then you pay.</p><div class="locked">Subscribe to read on.</div></article>
                    """)
            case "/private-thing":
                return .init(body: "", status: "302 Found", headers: ["Location: /accounts/login?next=%2Fprivate-thing"])
            case let path where path.hasPrefix("/accounts/login"):
                return .init(body: """
                    <title>Sign in</title><form><input name="user"><input type="password" name="pass"><button>Sign in</button></form>
                    """)
            case "/cookie-wall":
                return .init(body: """
                    <title>News</title>
                    <style>html, body { overflow: hidden }
                      #onetrust-consent-sdk { position: fixed; inset: 0; background: rgba(0,0,0,.6); z-index: 99 }
                      #onetrust-banner-sdk { position: absolute; left: 10%; right: 10%; top: 30%; height: 200px; background: white }</style>
                    <p>\(String(repeating: "Words of the article. ", count: 100))</p>
                    <div id="onetrust-consent-sdk"><div class="onetrust-pc-dark-filter"></div><div id="onetrust-banner-sdk">We value your privacy</div></div>
                    """)
            case "/heavy":
                return .init(body: "<title>Heavy</title><p>A heavy page.</p><script src=\"/big.js\"></script>")
            case "/big.js":
                return .init(body: bigScript, type: "text/javascript")
            case "/bot":
                return .init(body: "<title>Just a moment...</title><p>Checking your browser.</p>",
                             status: "403 Forbidden", headers: ["cf-mitigated: challenge", "Server: cloudflare"])
            case "/gone":
                return .init(body: "<title>Not found</title>", status: "404 Not Found")
            default:
                return .init(body: """
                    <title>A plain page</title><p>\(String(repeating: "Nothing in the way here. ", count: 80))</p>
                    """, headers: ["Set-Cookie: fieldcheck=1; Path=/; Max-Age=3600"])
            }
        }
    }

    func check(_ url: URL, limit: Duration = .seconds(8),
               prepare: @escaping (WKUserContentController, String?) -> Void = { _, _ in }) async -> LinkVerdict {
        await LinkChecker(url, limit: limit, settle: .milliseconds(150), site: { $0 }, prepare: prepare).run()
    }

    @Test func aPaywall() async throws {
        let server = try await Self.serve()
        defer { server.stop() }
        let verdict = await check(server.url.appending(path: "paywall"))
        #expect(verdict.findings == [.paywall])
    }

    @Test func aSignInWall() async throws {
        let server = try await Self.serve()
        defer { server.stop() }
        let verdict = await check(server.url.appending(path: "private-thing"))
        #expect(verdict.findings == [.signIn])
    }

    @Test func aCookieWall() async throws {
        let server = try await Self.serve()
        defer { server.stop() }
        let verdict = await check(server.url.appending(path: "cookie-wall"))
        #expect(verdict.findings == [.cookieWall])
    }

    @Test func aHeavyPage() async throws {
        let server = try await Self.serve()
        defer { server.stop() }
        let verdict = await check(server.url.appending(path: "heavy"))
        guard case .heavy(let bytes) = verdict.findings.first else {
            Issue.record("Not heavy: \(verdict.findings)")
            return
        }
        #expect(bytes > 6_000_000)
        #expect(verdict.text.hasPrefix("Heavy: 6."))
    }

    @Test func aCleanPageLooksClear() async throws {
        let server = try await Self.serve()
        defer { server.stop() }
        let verdict = await check(server.url)
        #expect(verdict.findings == [.clear])
        #expect(verdict.text == "Looks clear")
    }

    /// The page set a cookie on the visit; none of it reaches the everyday store.
    @Test func nothingReachesTheEverydayStore() async throws {
        let server = try await Self.serve()
        defer { server.stop() }
        let before = await WKWebsiteDataStore.default().httpCookieStore.allCookies().filter { $0.name == "fieldcheck" }
        #expect(before.isEmpty)
        _ = await check(server.url)
        let after = await WKWebsiteDataStore.default().httpCookieStore.allCookies().filter { $0.name == "fieldcheck" }
        #expect(after.isEmpty)
    }

    /// Third-party loads the blocker stopped, counted by site.
    @Test func blockedTrackersAreCounted() async throws {
        let server = try await PrivateServer.start { path, _ in
            path == "/"
                ? .init(body: "<title>Tracked</title><p>\(String(repeating: "Words. ", count: 100))</p>"
                    + "<script src=\"\(Self.otherHost)/track.js\"></script><img src=\"\(Self.otherHost)/pixel.gif\">")
                : .init(body: "", type: "text/javascript")
        }
        defer { server.stop() }
        Self.otherHost = server.otherSite.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let list = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "field.tests.linkcheck",
            encodedContentRuleList: #"[{"trigger":{"url-filter":"^https?://localhost"},"action":{"type":"block"}}]"#
        )
        let verdict = await check(server.url, prepare: { controller, _ in list.map(controller.add) })
        #expect(verdict.findings == [.clear, .trackers(1)])
        #expect(verdict.text == "Looks clear · 1 tracker blocked")
    }

    nonisolated(unsafe) static var otherHost = ""

    @Test func aBotCheckCouldntBeChecked() async throws {
        let server = try await Self.serve()
        defer { server.stop() }
        let verdict = await check(server.url.appending(path: "bot"))
        #expect(verdict == .couldntCheck)
    }

    @Test func aMissingPage() async throws {
        let server = try await Self.serve()
        defer { server.stop() }
        #expect(await check(server.url.appending(path: "gone")).findings == [.missing])
    }

    /// Nothing listening: it says so rather than waiting.
    @Test func nowhereCouldntBeChecked() async throws {
        let server = try await Self.serve()
        let url = server.url
        server.stop()
        let start = ContinuousClock.now
        #expect(await check(url) == .couldntCheck)
        #expect(ContinuousClock.now - start < .seconds(8))
    }

    /// Too slow: at the limit, before anything arrived, it gives up.
    @Test func tooSlowCouldntBeChecked() async throws {
        let server = try await PrivateServer.start { _, _ in
            Thread.sleep(forTimeInterval: 2)
            return .init(body: "<p>Late</p>")
        }
        defer { server.stop() }
        let start = ContinuousClock.now
        #expect(await check(server.url, limit: .milliseconds(400)) == .couldntCheck)
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    /// Slow but inside the limit: still read.
    @Test func aSlowPageInsideTheLimit() async throws {
        let server = try await PrivateServer.start { _, _ in
            Thread.sleep(forTimeInterval: 2.5)
            return .init(body: "<title>Late</title><p>\(String(repeating: "Here at last. ", count: 80))</p>")
        }
        defer { server.stop() }
        #expect(await check(server.url, limit: .seconds(6)).findings == [.clear])
    }

    /// The menu closing cancels the check, which stops at once.
    @Test func cancellingStops() async throws {
        let server = try await PrivateServer.start { _, _ in
            Thread.sleep(forTimeInterval: 2)
            return .init(body: "<p>Late</p>")
        }
        defer { server.stop() }
        let checker = LinkChecker(server.url, site: { $0 }, prepare: { _, _ in })
        let task = Task { await checker.run() }
        try await Task.sleep(for: .milliseconds(100))
        let start = ContinuousClock.now
        task.cancel()
        #expect(await task.value == .couldntCheck)
        #expect(ContinuousClock.now - start < .milliseconds(500))
    }

    // MARK: The menu

    func ids(_ elements: [UIMenuElement]) -> [String] {
        elements.flatMap { element -> [String] in
            if let menu = element as? UIMenu { return ids(menu.children) }
            return [(element as? UIAction)?.identifier.rawValue ?? "?"]
        }
    }

    /// Low Power Mode: the check waits for "Check Link", which keeps the
    /// menu up to show the answer.
    @Test func lowPowerWaitsToBeAsked() throws {
        let url = URL(string: "https://example.com/a")!
        let check = LinkCheck(url, lowPower: true, make: { LinkChecker($0, prepare: { _, _ in }) })
        #expect(check.state == .waiting)
        check.shown()
        #expect(check.state == .waiting)
        let menu = LinkMenu.menu(for: url, from: [], newTab: { _ in }, background: { _ in }, share: { _ in }, check: check)
        #expect(ids(menu).contains(LinkMenu.check.rawValue))
        let action = try #require(menu.flatMap { ($0 as? UIMenu)?.children ?? [] }
            .compactMap { $0 as? UIAction }.first { $0.identifier == LinkMenu.check })
        #expect(action.attributes.contains(.keepsMenuPresented))
        check.ask()
        #expect(check.state == .checking)
        check.cancel()
    }

    /// Otherwise it checks by itself, and the menu has no Check Link.
    @Test func otherwiseItChecksByItself() {
        let url = URL(string: "https://example.com/a")!
        let check = LinkCheck(url, lowPower: false, make: { LinkChecker($0, prepare: { _, _ in }) })
        #expect(check.automatic)
        let menu = LinkMenu.menu(for: url, from: [], newTab: { _ in }, background: { _ in }, share: { _ in }, check: check)
        #expect(!ids(menu).contains(LinkMenu.check.rawValue))
    }

    /// Read Later, Field's own, in place of WebKit's Add to Reading List,
    /// which goes to Safari's; with the tracking taken off.
    @Test func readLaterIsFieldsOwn() throws {
        var kept: URL?
        let menu = LinkMenu.menu(
            for: URL(string: "https://example.com/a")!,
            from: [UIAction(title: "Add to Reading List", identifier: UIAction.Identifier("WKElementActionTypeAddToReadingList")) { _ in }],
            newTab: { _ in }, background: { _ in }, readLater: { kept = $0 }, share: { _ in }
        )
        #expect(!ids(menu).contains("WKElementActionTypeAddToReadingList"))
        let action = try #require(menu.flatMap { ($0 as? UIMenu)?.children ?? [] }
            .compactMap { $0 as? UIAction }.first { $0.identifier == LinkMenu.readLater })
        #expect(action.title == "Read Later")
        action.performWithSender(nil, target: nil)
        #expect(kept == URL(string: "https://example.com/a"))
    }
}
