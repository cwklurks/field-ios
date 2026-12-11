import Foundation
import Testing
@testable import FieldKit

/// Reader's own logic: how long an article takes, the line under its title,
/// how its text is set, and the sites that always open in it.
struct ReadingTimeTests {
    @Test func countsWordsSeparatedByAnySpace() {
        #expect(ReadingTime.words(in: "one two\tthree\nfour  five") == 5)
        #expect(ReadingTime.words(in: "   ") == 0)
    }

    @Test func aShortArticleIsAMinute() {
        #expect(ReadingTime.minutes(for: "Hello there.") == 1)
        #expect(ReadingTime.minutes(for: "") == 1)
    }

    @Test func roundsToTheNearestMinuteAtAboutTwoHundredAndThirtyWords() {
        let words = { (n: Int) in Array(repeating: "word", count: n).joined(separator: " ") }
        #expect(ReadingTime.minutes(for: words(238 * 6)) == 6)
        #expect(ReadingTime.minutes(for: words(238 * 6 + 100)) == 6)
        #expect(ReadingTime.minutes(for: words(238 * 6 + 130)) == 7)
    }

    /// Chinese and Japanese aren't spaced into words, so each character counts.
    @Test func countsCharactersInScriptsWithoutSpaces() {
        let text = String(repeating: "読", count: 500 * 4)
        #expect(ReadingTime.minutes(for: text) == 4)
    }

    @Test func saysItPlainly() {
        #expect(ReadingTime.label(minutes: 1) == "1 min read")
        #expect(ReadingTime.label(minutes: 12) == "12 min read")
    }
}

struct ReaderLineTests {
    @Test func dropsALeadingBy() {
        #expect(ReaderLine.byline("By Jane Doe") == "Jane Doe")
        #expect(ReaderLine.byline("  by  Jane Doe ") == "Jane Doe")
        #expect(ReaderLine.byline("Bystander Jones") == "Bystander Jones")
    }

    /// Readability sometimes takes a whole paragraph for the byline.
    @Test func dropsABylineThatIsReallyAParagraph() {
        #expect(ReaderLine.byline(String(repeating: "word ", count: 40)) == nil)
        #expect(ReaderLine.byline("") == nil)
        #expect(ReaderLine.byline(nil) == nil)
    }

    @Test func readsPublishedTimesInTheFormsPagesUse() {
        let day = { (s: String) in ReaderLine.date(s).map { Calendar(identifier: .gregorian).dateComponents(in: .gmt, from: $0) } }
        #expect(day("2026-03-04T10:20:30Z")?.day == 4)
        #expect(day("2026-03-04T10:20:30.123+00:00")?.month == 3)
        #expect(day("2026-03-04")?.year == 2026)
        #expect(ReaderLine.date("last Tuesday") == nil)
        #expect(ReaderLine.date(nil) == nil)
    }

    @Test func joinsWhatItHasWithDots() {
        let date = ReaderLine.date("2026-03-04T12:00:00Z")
        let locale = Locale(identifier: "en_GB")
        #expect(ReaderLine.meta(byline: "Jane Doe", date: date, minutes: 6, locale: locale, zone: .gmt)
                == "Jane Doe · 4 Mar 2026 · 6 min read")
        #expect(ReaderLine.meta(byline: nil, date: nil, minutes: 2, locale: locale, zone: .gmt) == "2 min read")
    }

    /// Pages put their site's name in the title; Reader says it above instead.
    @Test func dropsTheSitesNameFromTheTitle() {
        #expect(ReaderLine.title("The Quiet Field | The Field Gazette", site: "The Field Gazette") == "The Quiet Field")
        #expect(ReaderLine.title("The Field Gazette – The Quiet Field", site: "the field gazette") == "The Quiet Field")
        #expect(ReaderLine.title("A - B", site: "Elsewhere") == "A - B")
        #expect(ReaderLine.title("The Field Gazette", site: "The Field Gazette") == "The Field Gazette")
        #expect(ReaderLine.title("Plain", site: nil) == "Plain")
    }

    /// With no site name in its metadata, the page's own heading shows
    /// where the title ends and the site's name begins.
    @Test func splitsTheSitesNameOffByThePagesHeading() {
        #expect(ReaderLine.split("The Hedgerow Ledger · The Weald Review", heading: "The Hedgerow Ledger")
                == .init(title: "The Hedgerow Ledger", site: "The Weald Review"))
        #expect(ReaderLine.split("Weald Review: The Hedgerow Ledger", heading: " The Hedgerow Ledger ")
                == .init(title: "The Hedgerow Ledger", site: "Weald Review"))
        #expect(ReaderLine.split("The Hedgerow Ledger", heading: "The Hedgerow Ledger") == .init(title: "The Hedgerow Ledger", site: nil))
        #expect(ReaderLine.split("Something else entirely", heading: "Menu") == .init(title: "Something else entirely", site: nil))
        #expect(ReaderLine.split("A story", heading: nil) == .init(title: "A story", site: nil))
    }

    @Test func aBylineKeepsOnlyTheName() {
        #expect(ReaderLine.byline("By Ada Marlow · 14 minute read") == "Ada Marlow")
        #expect(ReaderLine.byline("Ada Marlow | March 4") == "Ada Marlow")
    }

    @Test func namesTheSiteByItsNameOrItsHost() {
        #expect(ReaderLine.site(name: "The Verge", host: "www.theverge.com") == "The Verge")
        #expect(ReaderLine.site(name: "  ", host: "www.theverge.com") == "theverge.com")
        #expect(ReaderLine.site(name: nil, host: nil) == nil)
    }
}

struct ReaderStyleTests {
    @Test func startsAtAComfortableSize() {
        let style = ReaderStyle()
        #expect(style.size == 19)
        #expect(style.face == .serif)
        #expect(style.theme == .auto)
    }

    @Test func stepsThroughSizesAndStopsAtTheEnds() {
        var style = ReaderStyle()
        style.larger()
        #expect(style.size == 20)
        for _ in 0..<30 { style.larger() }
        #expect(style.size == ReaderStyle.sizes.last)
        #expect(!style.canGrow)
        for _ in 0..<30 { style.smaller() }
        #expect(style.size == ReaderStyle.sizes.first)
        #expect(!style.canShrink)
    }

    @Test func aSizeFromAnOlderListSnapsToTheNearestStep() {
        var style = ReaderStyle()
        style.sizeIndex = 99
        #expect(style.size == ReaderStyle.sizes.last)
    }

    @Test func roundTripsThroughJSON() throws {
        var style = ReaderStyle()
        style.larger()
        style.face = .sans
        style.theme = .paper
        let back = try JSONDecoder().decode(ReaderStyle.self, from: try JSONEncoder().encode(style))
        #expect(back == style)
    }

    /// Bigger type wants slightly tighter lines.
    @Test func lineHeightTightensAsTheTextGrows() {
        #expect(ReaderStyle.lineHeight(size: 17, face: .serif) > ReaderStyle.lineHeight(size: 30, face: .serif))
        #expect(ReaderStyle.lineHeight(size: 19, face: .serif) > ReaderStyle.lineHeight(size: 19, face: .sans))
    }
}

struct ReaderOfferTests {
    @Test func looksAtWebPagesBelowASitesFrontPage() {
        #expect(ReaderOffer.worthChecking(URL(string: "https://example.com/2026/03/a-story")!))
        #expect(ReaderOffer.worthChecking(URL(string: "http://example.com/post?id=4")!))
    }

    /// A front page is a list of articles, which Readability can mistake for one.
    @Test func skipsFrontPagesAndAnythingNotOnTheWeb() {
        #expect(!ReaderOffer.worthChecking(URL(string: "https://example.com/")!))
        #expect(!ReaderOffer.worthChecking(URL(string: "https://example.com")!))
        #expect(!ReaderOffer.worthChecking(URL(string: "https://example.com/index.html")!))
        #expect(!ReaderOffer.worthChecking(URL(string: "data:text/html,hi")!))
        #expect(!ReaderOffer.worthChecking(URL(string: "about:blank")!))
    }
}

struct ReaderSitesTests {
    @Test func aSiteIsOffUntilAsked() {
        let sites = ReaderSites()
        #expect(!sites.always("example.com", privately: false))
    }

    @Test func everydayChoicesAreKept() {
        var sites = ReaderSites()
        sites.set(true, for: "example.com", privately: false)
        #expect(sites.always("example.com", privately: false))
        #expect(sites.kept == ["example.com"])
        sites.set(false, for: "example.com", privately: false)
        #expect(sites.kept.isEmpty)
    }

    @Test func privateStartsFromEverydayButKeepsNothing() {
        var sites = ReaderSites(kept: ["news.com"])
        #expect(sites.always("news.com", privately: true))
        sites.set(true, for: "blog.com", privately: true)
        sites.set(false, for: "news.com", privately: true)
        #expect(sites.always("blog.com", privately: true))
        #expect(!sites.always("news.com", privately: true))
        #expect(sites.kept == ["news.com"])
        #expect(!sites.always("blog.com", privately: false))
        sites.endPrivate()
        #expect(sites.always("news.com", privately: true))
        #expect(!sites.always("blog.com", privately: true))
    }
}
