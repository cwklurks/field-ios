import FieldKit
import Foundation
import Testing
import WebKit
@testable import Field

/// The address menu's page tools against real pages: the desktop site,
/// page zoom and find, on a tab's own web view.
@Suite(.serialized)
@MainActor struct PageToolsTests {
    /// A page that says the user agent it was asked with, and what its
    /// script sees.
    static func server() async throws -> PrivateServer {
        try await PrivateServer.start { _, head in
            let agent = head.split(separator: "\r\n").first { $0.lowercased().hasPrefix("user-agent:") } ?? "none"
            return .init(body: """
            <!doctype html><meta name=viewport content="width=device-width"><p id=ua>\(agent)</p>
            <script>window.platform = navigator.platform</script>
            """)
        }
    }

    final class Finished { var urls: [URL] = [] }

    func tab(space: PrivateSpace? = nil) -> (Tab, Finished) {
        let tab = Tab(history: HistoryStore(directory: URL(filePath: "/dev/null"), seed: 0))
        tab.space = space
        let finished = Finished()
        tab.finished = { finished.urls.append($0) }
        tab.build()
        return (tab, finished)
    }

    func load(_ tab: Tab, _ url: URL, _ finished: Finished) async throws {
        let before = finished.urls.count
        tab.load(url)
        try #require(await eventually { finished.urls.count > before })
    }

    func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return false
    }

    func agent(_ tab: Tab) async throws -> String {
        try await tab.web?.evaluateJavaScript("document.getElementById('ua').textContent") as? String ?? ""
    }

    @Test func desktopSiteIsAskedForAndRemembered() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let sites = SiteStore.shared
        defer { sites.setDesktop(false, for: server.url, in: nil) }
        let (tab, finished) = tab()

        try await load(tab, server.url, finished)
        #expect(try await agent(tab).contains("iPhone"))

        sites.setDesktop(true, for: server.url, in: nil)
        let before = finished.urls.count
        tab.reload()
        try #require(await eventually { finished.urls.count > before })
        let desktop = try await agent(tab)
        #expect(desktop.contains("Macintosh"), "\(desktop)")
        #expect(!desktop.contains("iPhone"), "\(desktop)")
        // Sites take "Mobi" anywhere in it to mean a phone.
        #expect(!desktop.contains("Mobi"), "\(desktop)")
        let platform = try await tab.web?.evaluateJavaScript("window.platform") as? String
        #expect(platform == "MacIntel")

        // A new tab on the same site gets it too.
        let (other, otherFinished) = self.tab()
        try await load(other, server.url.appending(path: "another"), otherFinished)
        #expect(try await agent(other).contains("Macintosh"))
    }

    @Test func zoomIsAppliedWhenAPageCommits() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let sites = SiteStore.shared
        defer { sites.resetZoom(server.url, in: nil) }
        sites.zoomIn(server.url, in: nil)
        sites.zoomIn(server.url, in: nil)
        let (tab, finished) = tab()

        try await load(tab, server.url, finished)
        #expect(tab.web?.pageZoom == 1.25)

        // Another site has its own: none.
        try await load(tab, server.otherSite, finished)
        #expect(tab.web?.pageZoom == 1)
    }

    @Test func findIsThereOnEveryTab() {
        let (tab, _) = tab()
        #expect(tab.web?.isFindInteractionEnabled == true)
        #expect(tab.web?.findInteraction != nil)
    }

    /// What the menu's Find on Page does, on a page in a window: the find
    /// bar comes up, and goes when asked.
    @Test func findOnPageOpensAndCloses() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let (tab, finished) = tab()
        try await load(tab, server.url, finished)
        let web = try #require(tab.web)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        web.frame = window.bounds
        window.addSubview(web)
        // The app's own window is key again after, for the tests that need it.
        let key = scene.keyWindow
        window.makeKeyAndVisible()
        defer {
            web.removeFromSuperview()
            window.isHidden = true
            key?.makeKey()
        }

        web.findInteraction?.presentFindNavigator(showingReplace: false)
        #expect(await eventually { web.findInteraction?.isFindNavigatorVisible == true })
        web.findInteraction?.dismissFindNavigator()
        #expect(await eventually { web.findInteraction?.isFindNavigatorVisible == false })
    }

    // MARK: - what's kept

    func store() -> (SiteStore, UserDefaults) {
        let name = "PageToolsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (SiteStore(defaults: defaults), defaults)
    }

    @Test func everydaySettingsAreKeptBySite() {
        let (store, defaults) = store()
        store.setDesktop(true, for: URL(string: "https://shop.example.com/cart"), in: nil)
        store.zoomIn(URL(string: "https://example.com/")!, in: nil)
        let again = SiteStore(defaults: defaults)
        #expect(again.isDesktop(URL(string: "https://www.example.com/"), in: nil))
        #expect(again.zoom(for: URL(string: "https://example.com/a"), in: nil) == 1.15)
        #expect(again.zoom(for: URL(string: "https://example.org/"), in: nil) == 1)
    }

    @Test func privateSettingsAreNeverWrittenAndEndWithTheSession() async {
        let (store, defaults) = store()
        let page = URL(string: "https://example.com/")
        let space = PrivateSpace(temporary: FileManager.default.temporaryDirectory)
        space.open()
        store.setDesktop(true, for: page, in: space)
        store.zoomIn(page, in: space)
        #expect(store.isDesktop(page, in: space))
        #expect(store.zoom(for: page, in: space) == 1.15)
        #expect(!store.isDesktop(page, in: nil))
        #expect(defaults.data(forKey: SiteStore.key) == nil)
        #expect(!SiteStore(defaults: defaults).isDesktop(page, in: nil))

        await space.wipe()
        space.open()
        #expect(!store.isDesktop(page, in: space))
        #expect(store.zoom(for: page, in: space) == 1)
    }
}
