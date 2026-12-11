import Foundation
import Testing
@testable import FieldKit

/// What automatic Tidy offers that the word vectors can't see: loose tabs
/// on different sites whose titles share a name, "Lisbon" or "ThinkPad".
struct TidyThreadsTests {
    static let id = TidyTests.id

    func tab(_ n: Int, _ title: String, _ url: String) -> TabInfo {
        TabInfo(id: Self.id(n), title: title, url: URL(string: url)!)
    }

    func threads(_ tabs: [TabInfo]) -> [TidyGroup] {
        Tidy.Auto.threads(tabs, site: TidyTests.site)
    }

    var real: [TabInfo] {
        [
            tab(1, "Lisbon (LIS) flights from London | Google Flights", "https://www.google.com/travel/flights"),
            tab(2, "Memmo Alfama Hotel, Lisbon – Booking.com", "https://www.booking.com/hotel/pt/memmo-alfama.html"),
            tab(3, "Tram 28 in Lisbon: route, tickets and tips | Time Out", "https://www.timeout.com/lisbon/tram-28"),
            tab(4, "ThinkPad X1 Carbon Gen 13 | Lenovo US", "https://www.lenovo.com/us/en/p/x1-carbon"),
            tab(5, "X1 Carbon vs T14s Gen 6, which one? : r/thinkpad", "https://www.reddit.com/r/thinkpad/comments/1abc/"),
            tab(6, "Best trackpoint caps? : r/thinkpad", "https://www.reddit.com/r/thinkpad/comments/1abd/"),
            tab(7, "Inbox (3) - Gmail", "https://mail.google.com/mail/u/0/#inbox"),
            tab(8, "Drafts - Gmail", "https://mail.google.com/mail/u/0/#drafts"),
        ]
    }

    @Test func tabsThatShareANameAcrossSitesAreAThread() {
        let found = threads(real)
        #expect(found.map(\.name) == ["Lisbon", "ThinkPad"])
        #expect(found.map(\.ids) == [[1, 2, 3].map(Self.id), [4, 5, 6].map(Self.id)])
    }

    @Test func twoTabsAreNotAThread() {
        #expect(threads(Array(real.prefix(2))).isEmpty)
    }

    /// Tabs on one site are the site pass's to group, not a thread.
    @Test func oneSiteIsNotAThread() {
        let mail = (1...3).map { tab($0, "Kestrel invoice \($0) - Gmail", "https://mail.google.com/mail/u/0/#\($0)") }
        #expect(threads(mail).isEmpty)
    }

    /// "Review" in three titles says nothing about what they're reviews of.
    @Test func everydayWordsAreNotThreads() {
        let reviews = [
            tab(1, "Pixel 10 review", "https://a.com/1"),
            tab(2, "Dune review", "https://b.com/2"),
            tab(3, "Best ramen review 2026", "https://c.com/3"),
            tab(4, "The best running socks", "https://d.com/4"),
            tab(5, "Best ramen in 2026", "https://e.com/5"),
        ]
        #expect(threads(reviews).isEmpty)
    }

    /// A site's own name in titles is where the pages are, not what they're about.
    @Test func aSitesNameIsNotAThread() {
        let wire = [
            tab(1, "Markets wrap | Reuters", "https://www.reuters.com/markets"),
            tab(2, "Reuters: oil slips - Yahoo", "https://news.yahoo.com/1"),
            tab(3, "Reuters wire - MSN", "https://www.msn.com/2"),
        ]
        #expect(threads(wire).isEmpty)
    }

    /// A tab with two names in its title goes with the larger thread, and only there.
    @Test func aTabIsInOneThread() {
        let found = threads(real + [
            tab(9, "ThinkPad repair shops in Lisbon", "https://example.com/9"),
            tab(10, "Lisbon weather this week", "https://weather.example/10"),
        ])
        #expect(found.map(\.name) == ["Lisbon", "ThinkPad"])
        #expect(found[0].ids == [1, 2, 3, 9, 10].map(Self.id))
        #expect(found[1].ids == [4, 5, 6].map(Self.id))
    }

    @Test func aPluralIsTheSameName() {
        let found = threads([
            tab(1, "Kestrel nest boxes", "https://a.com/1"),
            tab(2, "Where kestrels hunt", "https://b.com/2"),
            tab(3, "Kestrel identification", "https://c.com/3"),
        ])
        #expect(found.map(\.name) == ["Kestrel"])
    }
}
