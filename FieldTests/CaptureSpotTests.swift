import Foundation
import PDFKit
import Testing
import UIKit
@testable import Field

/// The spot link on a real tab: copied from the address menu, and at the
/// end of every PDF Field hands over, the screenshot editor's included.
@Suite(.serialized)
@MainActor struct CaptureSpotTests {
    private static let html = """
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Long page</title>
    <style>html, body { margin: 0 } p { margin: 0; height: 200px; font: 16px/20px sans-serif }</style>
    \((0..<40).map { "<p>Chapter \($0) begins with the weather and ends with the tide on day \($0 + 1).</p>" }.joined())
    """

    private static let picture = """
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Picture</title>
    <style>html, body { margin: 0 } div { height: 3000px; background: teal }</style>
    <div></div>
    """

    private static func history() -> HistoryStore {
        HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("CaptureSpotTests-\(UUID().uuidString)"))
    }

    /// A tab whose page has painted, on screen in a window of its own,
    /// scrolled `y` points down.
    private func paintedTab(_ url: URL, scrolledTo y: Int = 0) async throws -> (Tab, UIWindow) {
        let tab = Tab(history: Self.history())
        tab.load(url)
        tab.build()
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        let web = try #require(tab.web)
        web.frame = window.bounds
        window.addSubview(web)
        window.isHidden = false
        for _ in 0..<100 where !tab.isPainted || tab.isLoading {
            try await Task.sleep(for: .milliseconds(100))
        }
        try #require(tab.isPainted)
        if y > 0 {
            _ = try await web.evaluateJavaScript("window.scrollTo(0, \(y)); 0")
            _ = try await web.callAsyncJavaScript(
                "await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))", contentWorld: .page)
        }
        return (tab, window)
    }

    private func links(onLastPageOf pdf: Data) throws -> [URL] {
        let document = try #require(PDFDocument(data: pdf))
        let last = try #require(document.page(at: document.pageCount - 1))
        return last.annotations.filter { $0.type == "Link" }.compactMap(\.url)
    }

    @Test func theEditorsFullPageEndsWithTheSpotLink() async throws {
        let server = try await CaptureServer.start(html: Self.html)
        defer { server.stop() }
        let (tab, window) = try await paintedTab(server.url, scrolledTo: 2400)
        defer { window.isHidden = true }
        let capture = Capture(page: { tab }, announce: { _ in })

        let (pdf, index, _) = await capture.fullPage()
        #expect(index == 0)
        let whole = try #require(pdf)
        let link = try #require(try links(onLastPageOf: whole).first)
        #expect(link.absoluteString.hasPrefix(server.url.absoluteString + "#:~:text=Chapter%2012%20begins%20with,"))
    }

    @Test func aCapturedPDFEndsWithTheSpotLinkAndAnImageDoesNot() async throws {
        let server = try await CaptureServer.start(html: Self.html)
        defer { server.stop() }
        let (tab, window) = try await paintedTab(server.url, scrolledTo: 2400)
        defer { window.isHidden = true }
        let capture = Capture(page: { tab }, announce: { _ in })

        let file = try #require(try await capture.make(.pdf))
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let link = try #require(try links(onLastPageOf: Data(contentsOf: file)).first)
        #expect(link.absoluteString.contains("#:~:text=Chapter%2012"))

        // The picture is the page and nothing else: 40 paragraphs of 200 points.
        let image = try #require(try await capture.make(.image))
        defer { try? FileManager.default.removeItem(at: image.deletingLastPathComponent()) }
        let size = try #require(UIImage(contentsOfFile: image.path)?.size)
        #expect(abs(size.height / size.width - 8000.0 / 390.0) < 0.05, "the picture is \(size)")
    }

    /// With no words on screen the PDF still says where it came from.
    @Test func aPageOfPicturesLinksToThePage() async throws {
        let server = try await CaptureServer.start(html: Self.picture)
        defer { server.stop() }
        let (tab, window) = try await paintedTab(server.url, scrolledTo: 1000)
        defer { window.isHidden = true }
        let capture = Capture(page: { tab }, announce: { _ in })

        let (pdf, _, _) = await capture.fullPage()
        let whole = try #require(pdf)
        #expect(try links(onLastPageOf: whole) == [server.url])
    }

    @Test func copyingPutsTheLinkOnThePasteboardAndSaysSo() async throws {
        let server = try await CaptureServer.start(html: Self.html)
        defer { server.stop() }
        let (tab, window) = try await paintedTab(server.url, scrolledTo: 2400)
        defer { window.isHidden = true }
        var said: [String] = []
        let capture = Capture(page: { tab }, announce: { said.append($0) })
        UIPasteboard.general.items = []

        await capture.copySpot()
        #expect(said == ["Copied a link to this spot."])
        let copied = try #require(UIPasteboard.general.url)
        #expect(copied.absoluteString.hasPrefix(server.url.absoluteString + "#:~:text=Chapter%2012%20begins%20with,"))
        #expect(UIPasteboard.general.string == copied.absoluteString)
    }

    /// In Private the link is Private's copy: this phone only, and forgotten
    /// with the wipe.
    @Test func aLinkCopiedInPrivateGoesWithTheWipe() async throws {
        let server = try await CaptureServer.start(html: Self.html)
        defer { server.stop() }
        let (tab, window) = try await paintedTab(server.url, scrolledTo: 2400)
        defer { window.isHidden = true }
        let capture = Capture(page: { tab }, announce: { _ in })
        capture.isPrivate = { true }
        UIPasteboard.general.items = []

        await capture.copySpot()
        #expect(UIPasteboard.general.url?.fragment()?.hasPrefix(":~:text=Chapter") == true)
        PrivatePasteboard.forget()
        #expect(!UIPasteboard.general.hasURLs)
    }

    @Test func withNoWordsOnScreenItSaysSoAndCopiesNothing() async throws {
        let server = try await CaptureServer.start(html: Self.picture)
        defer { server.stop() }
        let (tab, window) = try await paintedTab(server.url, scrolledTo: 1000)
        defer { window.isHidden = true }
        var said: [String] = []
        let capture = Capture(page: { tab }, announce: { said.append($0) })
        UIPasteboard.general.items = []

        await capture.copySpot()
        #expect(said == ["No words on screen to link to."])
        #expect(!UIPasteboard.general.hasURLs)
    }

    @Test func aBlankTabHasNoSpotToLinkTo() {
        let tab = Tab(history: Self.history())
        let capture = Capture(page: { tab }, announce: { _ in })
        #expect(capture.spotMenu(presenter: UIViewController(), source: nil) == nil)
    }

    /// A link that's copied or shared loses its tracking parameters and
    /// keeps its words.
    @Test func strippingALinkKeepsItsWords() throws {
        let link = try #require(URL(string: "https://example.com/story?utm_source=feed&id=4#:~:text=first%20words,last%20words"))
        #expect(Guarded.stripped(link).absoluteString == "https://example.com/story?id=4#:~:text=first%20words,last%20words")
    }
}
