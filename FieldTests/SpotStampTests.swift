import Foundation
import PDFKit
import Testing
import UIKit
@testable import Field

/// The last page of a captured PDF: where it came from, and a link back to
/// the words that were on screen. It's read back here the way Files and
/// Markup read it, with PDFKit.
@Suite(.serialized)
@MainActor struct SpotStampTests {
    private static let html = """
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Tide tables</title>
    <style>html, body { margin: 0 } p { margin: 0; height: 200px; font: 16px/20px sans-serif }</style>
    <p><a href="https://example.com/first">A link of the page's own</a></p>
    \((0..<40).map { "<p>Reading \($0) was taken at the harbour wall on day \($0 + 1) of the survey.</p>" }.joined())
    """

    private static let link = URL(string: "https://tides.example/tables#:~:text=Reading%2012%20was,the%20survey.")!

    private func pagePDF() async throws -> Data {
        let server = try await CaptureServer.start(html: Self.html)
        defer { server.stop() }
        let page = CapturePage()
        try await page.open(server.url)
        return try await PageCapture.pdf(of: page.web)
    }

    private func stamp(_ pdf: Data, spot: Bool = true, dark: Bool = false) -> Data {
        SpotStamp.stamp(pdf, with: .init(link: Self.link, spot: spot, title: "Tide tables", host: "tides.example",
                                         date: Date(timeIntervalSince1970: 1_800_000_000), dark: dark))
    }

    @Test func theLastPageLinksBackToTheSpot() async throws {
        let pdf = try await pagePDF()
        let stamped = try #require(PDFDocument(data: stamp(pdf)))
        let before = try #require(PDFDocument(data: pdf))
        #expect(stamped.pageCount == before.pageCount + 1)
        let last = try #require(stamped.page(at: stamped.pageCount - 1))
        let links = last.annotations.filter { $0.type == "Link" }
        #expect(links.count == 1)
        #expect(links.first?.url == Self.link)
        // The whole strip is the target, not just the words.
        #expect(links.first?.bounds == last.bounds(for: .mediaBox))
    }

    @Test func itSaysWhereThePageCameFromInWords() async throws {
        let stamped = try #require(PDFDocument(data: stamp(try await pagePDF())))
        let text = try #require(stamped.page(at: stamped.pageCount - 1)?.string)
        #expect(text.contains("Tide tables"))
        #expect(text.contains("tides.example"))
        #expect(text.contains("Open where you were"))
    }

    @Test func withoutASpotItLinksToThePage() async throws {
        let stamped = try #require(PDFDocument(data: stamp(try await pagePDF(), spot: false)))
        let text = try #require(stamped.page(at: stamped.pageCount - 1)?.string)
        #expect(text.contains("Open this page"))
        #expect(!text.contains("Open where you were"))
    }

    @Test func itIsAsWideAsThePageAndThePageIsUntouched() async throws {
        let pdf = try await pagePDF()
        let sizes = PageCapture.pageSizes(pdf)
        let stamped = stamp(pdf)
        let after = PageCapture.pageSizes(stamped)
        #expect(Array(after.dropLast()) == sizes)
        #expect(after.last?.width == sizes.first?.width)
        #expect(after.last?.height == SpotStamp.height)
        // The page's own links are still links.
        let first = try #require(PDFDocument(data: stamped)?.page(at: 0))
        #expect(first.annotations.contains { $0.url?.absoluteString == "https://example.com/first" })
    }

    @Test func somethingThatIsNotAPDFComesBackAsItWas() {
        let junk = Data("not a pdf".utf8)
        #expect(stamp(junk) == junk)
    }
}
