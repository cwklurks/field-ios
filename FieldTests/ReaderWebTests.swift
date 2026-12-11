import FieldKit
import Foundation
import os
import Testing
import UIKit
import WebKit
@testable import Field

/// Reader against real pages on loopback: an article is offered and read
/// from a copy of the page, a page that isn't one isn't offered, and nothing
/// from the article runs or fetches in Reader except its pictures.
@Suite(.serialized)
@MainActor struct ReaderWebTests {
    /// The paths the server was asked for.
    nonisolated final class Asked: Sendable {
        private let paths = OSAllocatedUnfairLock(initialState: [String]())
        func add(_ path: String) { paths.withLock { $0.append(path) } }
        var all: [String] { paths.withLock { $0 } }
    }

    static func server(_ asked: Asked) async throws -> PrivateServer {
        try await PrivateServer.start { path, _ in
            asked.add(path)
            if path.hasPrefix("/figure.svg") {
                return .init(body: ##"<svg xmlns="http://www.w3.org/2000/svg" width="600" height="300"><rect width="600" height="300" fill="#ccc"/></svg>"##,
                             type: "image/svg+xml")
            }
            if path.hasPrefix("/list") { return .init(body: list) }
            return .init(body: article)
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

    @Test func anArticleIsOfferedAndRead() async throws {
        let asked = Asked()
        let server = try await Self.server(asked)
        defer { server.stop() }
        let (tab, finished) = tab()
        let url = server.url.appending(path: "2026/03/the-quiet-field")
        try await load(tab, url, finished)
        #expect(await eventually { tab.readable })

        let article = try #require(await Reader.article(of: tab))
        #expect(article.title == "The Quiet Field")
        #expect(article.byline == "Jane Doe")
        #expect(article.site == "The Field Gazette")
        #expect(article.published != nil)
        #expect(article.text.contains("Hedgerows hold more than they seem to"))
        #expect(article.html.contains("<figure"))
        #expect(article.html.contains("<figcaption"))
        #expect(article.html.contains("<pre"))
        #expect(article.html.contains("class=\"table\""))
        // The footnote's link stays on the page.
        #expect(article.html.contains("href=\"#note-1\""))
        #expect(article.minutes >= 2)
    }

    @Test func thePageItselfIsNeverTouched() async throws {
        let server = try await Self.server(Asked())
        defer { server.stop() }
        let (tab, finished) = tab()
        try await load(tab, server.url.appending(path: "2026/03/the-quiet-field"), finished)
        let before = try await tab.web?.evaluateJavaScript("document.documentElement.outerHTML") as? String
        _ = try #require(await Reader.article(of: tab))
        let after = try await tab.web?.evaluateJavaScript("document.documentElement.outerHTML") as? String
        #expect(before != nil)
        #expect(before == after)
    }

    @Test func aPageThatIsNotAnArticleIsNotOffered() async throws {
        let server = try await Self.server(Asked())
        defer { server.stop() }
        let (tab, finished) = tab()
        try await load(tab, server.url.appending(path: "list"), finished)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!tab.readable)
        #expect(Reader.menuItem(for: tab, presenter: UIViewController()) == nil)
    }

    /// A site's front page is a list, however long its paragraphs.
    @Test func aFrontPageIsNotOffered() async throws {
        let server = try await Self.server(Asked())
        defer { server.stop() }
        let (tab, finished) = tab()
        try await load(tab, server.url, finished)
        try await Task.sleep(for: .milliseconds(600))
        #expect(!tab.readable)
    }

    @Test func theArticleCarriesNothingThatRuns() async throws {
        let server = try await Self.server(Asked())
        defer { server.stop() }
        let (tab, finished) = tab()
        try await load(tab, server.url.appending(path: "2026/03/the-quiet-field"), finished)
        let html = try #require(await Reader.article(of: tab)).html.lowercased()
        for found in ["<script", "onerror", "onclick", "javascript:", "<iframe", "srcdoc", "style=", "<form", "<object", "<embed"] {
            #expect(!html.contains(found), "\(found) is still in the article")
        }
        // The video frame is a link to the video instead.
        #expect(html.contains("video on youtube.com"))
    }

    @Test func aScriptInTheArticleNeverRunsInReader() async throws {
        let asked = Asked()
        let server = try await Self.server(asked)
        defer { server.stop() }
        let (tab, finished) = tab()
        let url = server.url.appending(path: "2026/03/the-quiet-field")
        try await load(tab, url, finished)
        let article = try #require(await Reader.article(of: tab))
        let reader = try await show(article, over: tab)
        #expect(try await page(reader, "document.querySelectorAll('script').length") as? Int == 0)
        #expect(try await page(reader, "typeof window.ranInReader") as? String == "undefined")
        // Its picture is there; nothing else was asked for from Reader.
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await page(reader, "document.querySelector('figure img').naturalWidth") as? Int == 600)
        #expect(!asked.all.contains { $0.hasPrefix("/beacon") && $0.contains("reader") })
    }

    /// The second wall, on its own: an article that somehow still carried a
    /// script and a handler, and the page refuses both.
    @Test func readersPageRunsNothingEvenIfTheCleaningMissedIt() async throws {
        let asked = Asked()
        let server = try await Self.server(asked)
        defer { server.stop() }
        let (tab, finished) = tab()
        let url = server.url.appending(path: "2026/03/the-quiet-field")
        try await load(tab, url, finished)
        let hostile = """
        <p>Words.</p><script>window.ranInReader = 1; new Image().src = "\(server.url.absoluteString)beacon-reader-script";</script>
        <img src="\(server.url.absoluteString)missing.png" onerror="window.ranInReader = 2">
        <iframe src="\(server.url.absoluteString)beacon-reader-frame"></iframe>
        """
        let article = try #require(ReaderArticle(url: url, script: ["title": "T", "html": hostile, "text": "Words."]))
        let reader = try await show(article, over: tab)
        try await Task.sleep(for: .milliseconds(400))
        #expect(try await page(reader, "typeof window.ranInReader") as? String == "undefined")
        #expect(!asked.all.contains { $0.hasPrefix("/beacon-reader") })
    }

    @Test func alwaysUsingReaderIsKeptForEverydayButNotPrivate() throws {
        let suite = "reader.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReaderStore(defaults: defaults)
        let url = URL(string: "https://news.example.com/2026/a-story")!
        let space = PrivateSpace()
        space.open()

        store.setAlways(true, for: url, in: space)
        #expect(store.always(for: url, in: space))
        #expect(!store.always(for: url, in: nil))
        #expect(defaults.stringArray(forKey: ReaderStore.sitesKey) == nil)

        store.setAlways(true, for: url, in: nil)
        #expect(ReaderStore(defaults: defaults).always(for: URL(string: "https://example.com/other")!, in: nil))
    }

    /// What `script` gives in Reader's page, in the page's own world.
    private func page(_ reader: ReaderView, _ script: String) async throws -> Any? {
        try await reader.web.evaluateJavaScript(script, contentWorld: .page)
    }

    /// Reader over the tab, its article on screen.
    private func show(_ article: ReaderArticle, over tab: Tab) async throws -> ReaderView {
        let task = Task<ReaderArticle?, Never> { article }
        let reader = ReaderView(tab: tab, url: article.url, article: task)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = reader
        window.isHidden = false
        try #require(await eventually { reader.shown })
        return reader
    }

    nonisolated static let list = """
    <!doctype html><title>All stories</title><nav><a href="/a">Home</a> <a href="/b">World</a></nav>
    <ul><li><a href="/1">One story</a></li><li><a href="/2">Another story</a></li><li><a href="/3">A third</a></li></ul>
    <p>Sign up for our newsletter.</p>
    """

    nonisolated static let article: String = {
        let paragraph = """
        Hedgerows hold more than they seem to. A single mile of old hawthorn and hazel can shelter dozens of \
        nesting birds, hundreds of kinds of insect and the small mammals that live on both, and it does this \
        while marking a boundary that may be a thousand years old. Walk one slowly in early summer and you \
        notice the layers: the canopy, the dense middle, the damp base where the ground flora keeps to itself.
        """
        let body = (1...9).map { "<p>\(paragraph) (\($0))</p>" }.joined(separator: "\n")
        return """
        <!doctype html><html lang="en"><head><meta charset="utf-8">
        <title>The Quiet Field | The Field Gazette</title>
        <meta property="og:site_name" content="The Field Gazette">
        <meta name="author" content="Jane Doe">
        <meta property="article:published_time" content="2026-03-04T09:00:00Z">
        <script>window.ranOnPage = true; new Image().src = "/beacon-page";</script>
        </head><body>
        <header><nav><a href="/">Home</a> <a href="/world">World</a> <a href="/nature">Nature</a></nav></header>
        <article>
        <h1>The Quiet Field</h1>
        <p class="byline">By Jane Doe</p>
        \(body)
        <figure><img src="/figure.svg" width="600" height="300" alt="A hedge" onerror="window.ranInReader = 3">
        <figcaption>A hawthorn hedge in May.</figcaption></figure>
        <p>A note on counting.<sup><a href="#note-1" onclick="window.ranInReader = 4">1</a></sup>
        Read <a href="javascript:window.ranInReader = 5">this</a> and <a href="/next" style="color:red">the next one</a>.</p>
        <blockquote><p>Every hedge is a record of the people who kept it.</p></blockquote>
        <pre><code>count = hedges.filter { $0.age > 100 }.count</code></pre>
        <table><tr><th>Species</th><th>Count</th></tr><tr><td>Hawthorn</td><td>41</td></tr></table>
        <iframe data-src="https://www.youtube.com/embed/abc123" width="560" height="315" title="A walk"></iframe>
        <iframe srcdoc="<script>parent.ranInReader = 6</script>"></iframe>
        <script>if (location.protocol === "about:") { window.ranInReader = 7; new Image().src = "/beacon-reader-inline"; }</script>
        <ol><li id="note-1">Counted by hand, twice.</li></ol>
        </article>
        <footer><p>© The Field Gazette</p></footer>
        </body></html>
        """
    }()
}
