import FieldKit
import Foundation
import Testing
import UIKit
import WebKit
@testable import Field

/// The spot link on real pages: a long page scrolled part way, the link
/// made from what's on screen, and that link opened in a fresh web view,
/// which has to land on the same words.
@Suite(.serialized)
@MainActor struct PageSpotTests {
    /// Sixty paragraphs, each 200 points tall and each saying its number.
    private static let article = """
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Long article</title>
    <style>html, body { margin: 0 } p { margin: 0; height: 200px; font: 16px/20px sans-serif }</style>
    \((0..<60).map { "<p id=p\($0)>Paragraph \($0) of the journal covers the notes for week \($0 + 100) in <b>full</b> detail.</p>" }.joined())
    """

    /// The same words in every entry: only the heading above tells them apart.
    private static let repeating = """
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Repeats</title>
    <style>html, body { margin: 0 } h2 { margin: 0; height: 40px; font: 20px/40px sans-serif } p { margin: 0; height: 760px; font: 16px/20px sans-serif }</style>
    \((0..<12).map { "<h2>Entry \($0)</h2><p id=p\($0)>Observers kept notebooks and compared them each spring.</p>" }.joined())
    """

    private func open(_ html: String, scrolledTo y: CGFloat = 0) async throws -> (CapturePage, CaptureServer) {
        let server = try await CaptureServer.start(html: html)
        let page = CapturePage()
        try await page.open(server.url)
        if y > 0 {
            // By the page's own scroll: right after a load the scroll view
            // can still be at the scale from before the viewport applied.
            try await settle(page)
            _ = try await page.web.evaluateJavaScript("window.scrollTo(0, \(y)); 0")
            try await settle(page)
        }
        return (page, server)
    }

    /// A frame or two, for the page to hear about a scroll.
    private func settle(_ page: CapturePage) async throws {
        _ = try await page.web.callAsyncJavaScript(
            "await new Promise(done => requestAnimationFrame(() => requestAnimationFrame(done)))", contentWorld: .page)
    }

    /// Where `id` sits on screen, from the top of what the status bar leaves.
    private func top(of id: String, in page: CapturePage) async throws -> Double {
        let found = try await page.web.evaluateJavaScript("document.getElementById('\(id)').getBoundingClientRect().top")
        return try #require(found as? Double)
    }

    /// Asks until the page has scrolled, for a text directive to take effect.
    private func scrolled(_ page: CapturePage) async throws -> Double {
        for _ in 0..<60 {
            if let y = try await page.web.evaluateJavaScript("window.scrollY") as? Double, y > 0 { return y }
            try await Task.sleep(for: .milliseconds(50))
        }
        return 0
    }

    @Test func theLinkNamesTheWordsOnScreen() async throws {
        let (page, server) = try await open(Self.article, scrolledTo: 4000)
        defer { server.stop() }
        let seen = try #require(await PageSpot.seen(in: page.web))
        // 4,000 points down is the top of paragraph 20.
        #expect(seen.start == "Paragraph 20 of the")
        #expect(seen.end?.hasSuffix("detail.") == true)
        let link = try #require(await PageSpot.link(to: page.web, at: server.url))
        #expect(link.absoluteString.hasPrefix(server.url.absoluteString + "#:~:text=Paragraph%2020%20of%20the,"))
    }

    @Test func openingTheLinkScrollsToThePassage() async throws {
        let (page, server) = try await open(Self.article, scrolledTo: 4000)
        defer { server.stop() }
        let link = try #require(await PageSpot.link(to: page.web, at: server.url))

        let fresh = CapturePage()
        try await fresh.open(link)
        #expect(try await scrolled(fresh) > 0)
        let place = try await top(of: "p20", in: fresh)
        let height = Double(fresh.web.bounds.height)
        #expect(place >= 0 && place < height, "paragraph 20 is at \(place), off a screen \(height) tall")
    }

    /// Every entry says the same thing, so the link has to carry the
    /// heading before it, and the browser has to honour that.
    @Test func aRepeatedPassageStillLandsOnItsOwnCopy() async throws {
        let (page, server) = try await open(Self.repeating, scrolledTo: 7 * 800 + 40)
        defer { server.stop() }
        let seen = try #require(await PageSpot.seen(in: page.web))
        #expect(seen.prefix == "7")
        let link = try #require(seen.link(on: server.url))

        let fresh = CapturePage()
        try await fresh.open(link)
        #expect(try await scrolled(fresh) > 0)
        let place = try await top(of: "p7", in: fresh)
        #expect(place >= 0 && place < Double(fresh.web.bounds.height))
    }

    @Test func aPageWithNoWordsOnScreenHasNoLink() async throws {
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>html, body { margin: 0 } div { height: 3000px; background: teal }</style>
        <p>Above the picture.</p><div></div><p>Below the picture.</p>
        """
        let (page, server) = try await open(html, scrolledTo: 1000)
        defer { server.stop() }
        #expect(await PageSpot.seen(in: page.web) == nil)
        #expect(await PageSpot.link(to: page.web, at: server.url) == nil)
    }

    /// A header that stays put is on screen everywhere, so it says nothing
    /// about where the page is; nor do words the page keeps hidden.
    @Test func aFixedHeaderAndHiddenWordsAreNotTheSpot() async throws {
        let html = """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
        <style>
          html, body { margin: 0 } p { margin: 0; height: 200px; font: 16px/20px sans-serif }
          header { position: fixed; top: 0; left: 0; right: 0; height: 40px; background: #eee }
        </style>
        <header>Site menu and search</header>
        \((0..<40).map { "<p>Line \($0) of the story <span style='display:none'>hidden words</span>goes on here.</p>" }.joined())
        """
        let (page, server) = try await open(html, scrolledTo: 2000)
        defer { server.stop() }
        let seen = try #require(await PageSpot.seen(in: page.web))
        #expect(seen.start == "Line 10 of the")
        #expect(!seen.fragment.contains("hidden"))
    }

    /// The way back for a page that didn't keep its place: found by Field's
    /// own script, scrolled to, and marked where the page's own world can
    /// see the mark.
    @Test func showingADirectiveScrollsToItAndMarksIt() async throws {
        let (page, server) = try await open(Self.article)
        defer { server.stop() }
        let directive = TextDirective(start: "Paragraph 31 of the", end: "in full detail.")
        #expect(await PageSpot.show(directive, in: page.web))
        try await settle(page)
        let place = try await top(of: "p31", in: page)
        #expect(place >= 0 && place < 100)
        let marked = try await page.web.evaluateJavaScript("CSS.highlights.has('field-spot')") as? Bool
        #expect(marked == true)
    }

    /// A screenful of words is found whole, and only its first paragraph
    /// is marked: enough to say where, without painting the screen.
    @Test func aPassageAcrossParagraphsMarksOnlyItsFirst() async throws {
        let (page, server) = try await open(Self.article)
        defer { server.stop() }
        let directive = TextDirective(start: "of the journal covers the notes for week 131", end: "Paragraph 34 of the journal")
        #expect(await PageSpot.show(directive, in: page.web))
        try await settle(page)
        let marked = try await page.web.evaluateJavaScript("[...CSS.highlights.get('field-spot')][0].toString()") as? String
        #expect(marked == "of the journal covers the notes for week 131 in full detail.")
    }

    @Test func showingWordsThePageNoLongerHasFindsNothing() async throws {
        let (page, server) = try await open(Self.article)
        defer { server.stop() }
        #expect(await PageSpot.show(TextDirective(start: "words that are not there"), in: page.web) == false)
        #expect(try await page.web.evaluateJavaScript("window.scrollY") as? Double == 0)
    }
}
