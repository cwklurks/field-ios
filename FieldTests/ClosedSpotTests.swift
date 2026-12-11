import FieldKit
import Foundation
import Testing
import UIKit
import WebKit
@testable import Field

/// A closed tab, reopened: its card showed the page part way down, so that
/// is where it has to come back, whether WebKit puts it there or Field
/// has to find the words again.
@Suite(.serialized)
@MainActor struct ClosedSpotTests {
    private static let paragraphs = (0..<60).map {
        "<p id=p\($0)>Paragraph \($0) of the journal covers the notes for week \($0 + 100) in full detail.</p>"
    }.joined()

    private static let article = """
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Long article</title>
    <style>html, body { margin: 0 } p { margin: 0; height: 200px; font: 16px/20px sans-serif }</style>
    \(paragraphs)
    """

    /// The second time it loads it has a tall banner above the article, so
    /// the same scroll offset is another part of the page.
    private static let shifting = """
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Shifting article</title>
    <style>html, body { margin: 0 } p { margin: 0; height: 200px; font: 16px/20px sans-serif }</style>
    <script>
      if (localStorage.getItem("seen")) document.write('<div style="height: 3000px"></div>');
      localStorage.setItem("seen", "1");
    </script>
    \(paragraphs)
    """

    private let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("ClosedSpotTests-\(UUID().uuidString)"))

    private func tabs() -> Tabs {
        Tabs(history: history, restoring: Session.Shape(), store: SessionStore(directory: nil), snapshots: Snapshots(directory: nil))
    }

    /// Builds `tab`'s web view on screen and waits for its page.
    private func show(_ tab: Tab) async throws -> UIWindow {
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
        return window
    }

    private func frames(_ tab: Tab) async throws {
        _ = try await tab.web?.callAsyncJavaScript(
            "await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))", contentWorld: .page)
    }

    private func top(of id: String, in tab: Tab) async throws -> Double {
        let found = try await tab.web?.evaluateJavaScript("document.getElementById('\(id)').getBoundingClientRect().top")
        return try #require(found as? Double)
    }

    /// Opens `url`, scrolls 4,000 points down (paragraph 20), leaves the
    /// tab as the grid would, closes it and reopens it.
    private func closedAndReopened(_ url: URL, in tabs: Tabs) async throws -> (Tab, UIWindow) {
        let tab = tabs.current
        tab.load(url)
        let window = try await show(tab)
        _ = try await tab.web?.evaluateJavaScript("window.scrollTo(0, 4000); 0")
        try await frames(tab)
        tabs.capture(tab)
        for _ in 0..<50 where tabs.spots.mark(for: tab.id) == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(tabs.spots.mark(for: tab.id)?.words.start == "Paragraph 20 of the")
        tabs.close(tab)
        window.isHidden = true

        let back = try #require(tabs.reopen())
        #expect(back.id == tab.id)
        return (back, try await show(back))
    }

    @Test func aReopenedTabComesBackToTheWordsItWasOn() async throws {
        let server = try await CaptureServer.start(html: Self.article)
        defer { server.stop() }
        let tabs = tabs()
        let (back, window) = try await closedAndReopened(server.url, in: tabs)
        defer { window.isHidden = true }

        // WebKit puts it back itself when it had noted the scroll before
        // the tab closed, and Field finds the words when it hadn't. Either
        // way the page is there, and marked only if Field moved it.
        let found = await tabs.spots.restoring?.value
        try await frames(back)
        let place = try await top(of: "p20", in: back)
        #expect(place >= 0 && place < 200, "paragraph 20 is at \(place)")
        let marked = try await back.web?.evaluateJavaScript("CSS.highlights.has('field-spot')") as? Bool
        #expect(marked == found)
    }

    /// WebKit puts it back at the same offset, which is now three thousand
    /// points short. Field finds the words.
    @Test func aPageThatCameBackDifferentIsFoundByItsWords() async throws {
        let server = try await CaptureServer.start(html: Self.shifting)
        defer { server.stop() }
        let tabs = tabs()
        let (back, window) = try await closedAndReopened(server.url, in: tabs)
        defer { window.isHidden = true }

        let found = await tabs.spots.restoring?.value
        #expect(found == true)
        try await frames(back)
        let place = try await top(of: "p20", in: back)
        #expect(place >= 0 && place < 200, "paragraph 20 is at \(place)")
        let marked = try await back.web?.evaluateJavaScript("CSS.highlights.has('field-spot')") as? Bool
        #expect(marked == true)
    }

    /// The words are gone from the page: it stays where WebKit left it.
    @Test func aPageWithoutTheWordsIsLeftAlone() async throws {
        let server = try await CaptureServer.start(html: Self.article)
        defer { server.stop() }
        let tabs = tabs()
        let tab = tabs.current
        tab.load(server.url)
        let window = try await show(tab)
        defer { window.isHidden = true }
        #expect(await PageSpot.shows(TextDirective(start: "words that are not there"), in: try #require(tab.web)) == nil)
        #expect(await PageSpot.shows(TextDirective(start: "Paragraph 1 of the"), in: try #require(tab.web)) == true)
        #expect(await PageSpot.shows(TextDirective(start: "Paragraph 30 of the"), in: try #require(tab.web)) == false)
    }

    /// The tab that falls off the end of Recently Closed takes its mark with it.
    @Test func aTabNoLongerReopenableKeepsNoMark() async throws {
        let server = try await CaptureServer.start(html: Self.article)
        defer { server.stop() }
        let tabs = tabs()
        let first = tabs.current
        first.load(server.url)
        let window = try await show(first)
        defer { window.isHidden = true }
        await tabs.spots.note(first)
        #expect(tabs.spots.mark(for: first.id) != nil)
        tabs.close(first)
        #expect(tabs.spots.mark(for: first.id) != nil)
        for i in 0..<tabs.closed.cap {
            let tab = tabs.newTab(URL(string: "about:blank#\(i)"))
            tabs.close(tab)
        }
        #expect(tabs.spots.mark(for: first.id) == nil)
    }
}
