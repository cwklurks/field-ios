import Foundation
import NaturalLanguage
import Testing
@testable import FieldKit
@testable import Field

/// Automatic Tidy's placement on the phone's own word vectors, over tabs
/// like real ones: a tab about a group's topic joins it, and one that only
/// brushes against it stays loose. Where `Tidy.placeBelow` and
/// `Tidy.placeLead` come from.
struct AutoTidyVectorsTests {
    static let id = TidyEngineTests.id

    static func tab(_ n: Int, _ title: String, _ url: String) -> TabInfo {
        TabInfo(id: id(n), title: title, url: URL(string: url)!)
    }

    static let groups = [
        Tidy.Home(id: id(901), name: "ThinkPad shopping", members: [
            tab(1, "ThinkPad X1 Carbon Gen 13 Aura Edition | Lenovo US", "https://www.lenovo.com/x1"),
            tab(2, "Lenovo ThinkPad X1 Carbon G13 review - Notebookcheck.net", "https://www.notebookcheck.net/x1"),
            tab(3, "X1 Carbon vs T14s Gen 6, which one? : r/thinkpad", "https://www.reddit.com/r/thinkpad/1"),
        ]),
        Tidy.Home(id: id(902), name: "Sourdough", members: [
            tab(4, "Simple Sourdough Starter From Scratch | King Arthur Baking", "https://www.kingarthurbaking.com/s"),
            tab(5, "A Beginner's Sourdough Bread Recipe | The Perfect Loaf", "https://www.theperfectloaf.com/b"),
            tab(6, "Which size Dutch oven for a 1kg loaf? : r/Breadit", "https://www.reddit.com/r/Breadit/1"),
        ]),
        Tidy.Home(id: id(903), name: "Lisbon trip", members: [
            tab(7, "Lisbon travel guide - Lonely Planet", "https://www.lonelyplanet.com/lisbon"),
            tab(8, "Memmo Alfama Hotel, Lisbon – Booking.com", "https://www.booking.com/memmo"),
            tab(9, "Flights to Lisbon | TAP Air Portugal", "https://www.flytap.com/lis"),
            tab(10, "Time Out Market Lisboa", "https://www.timeoutmarket.com/lisboa"),
        ]),
        Tidy.Home(id: id(904), name: "Swift 6", members: [
            tab(11, "Migrating to Swift 6 | Swift.org", "https://www.swift.org/migration"),
            tab(12, "Swift concurrency by example - Hacking with Swift", "https://www.hackingwithswift.com/c"),
            tab(13, "Structured concurrency in Swift - WWDC21 - Apple Developer", "https://developer.apple.com/videos/1"),
        ]),
    ]

    /// Each belongs in the group named.
    static let belong: [(TabInfo, Int)] = [
        (tab(21, "ThinkPad T14s Gen 6 review: the best business laptop? - The Verge", "https://www.theverge.com/t14s"), 901),
        (tab(22, "No-knead sourdough bread recipe | Serious Eats", "https://www.seriouseats.com/nk"), 902),
        (tab(23, "Rye sourdough loaf – Breadtopia", "https://breadtopia.com/rye"), 902),
        (tab(24, "Best things to do in Lisbon - Time Out", "https://www.timeout.com/lisbon"), 903),
        (tab(25, "Cheap hotels in Lisbon city centre | Hotels.com", "https://www.hotels.com/lis"), 903),
        (tab(26, "Swift 6 strict concurrency explained - Swift by Sundell", "https://www.swiftbysundell.com/6"), 904),
        (tab(27, "Lenovo ThinkPad X1 Carbon price drop - Slickdeals", "https://slickdeals.net/x1"), 901),
        (tab(28, "Pastéis de Belém, Lisbon - Tripadvisor", "https://www.tripadvisor.com/belem"), 903),
        (tab(29, "How to feed a sourdough starter | Bon Appétit", "https://www.bonappetit.com/starter"), 902),
        (tab(30, "Actors and data races in Swift - Point-Free", "https://www.pointfree.co/actors"), 904),
    ]

    /// None of these belongs anywhere.
    static let apart = [
        tab(31, "Fed holds rates steady as inflation cools | Reuters", "https://www.reuters.com/f"),
        tab(32, "Arsenal 2-1 Benfica: Champions League report - BBC Sport", "https://www.bbc.co.uk/sport/1"),
        tab(33, "Vancouver 7 day weather forecast - Environment Canada", "https://weather.gc.ca/v"),
        tab(34, "How to fix a leaking tap - YouTube", "https://www.youtube.com/watch?v=1"),
        tab(35, "Inbox (3) - Gmail", "https://mail.google.com/mail"),
        tab(36, "The best running shoes of 2026 | Wirecutter", "https://www.nytimes.com/wirecutter/shoes"),
        tab(37, "Tokyo travel guide - Lonely Planet Japan", "https://www.lonelyplanet.jp/tokyo"),
        tab(38, "Chicken tikka masala recipe - BBC Good Food", "https://www.bbcgoodfood.com/tikka"),
        tab(39, "MacBook Air M4 review - The Verge", "https://www.theverge.com/mba"),
        tab(40, "Banana bread recipe - Sally's Baking", "https://sallysbakingaddiction.com/banana"),
        tab(41, "Python asyncio tutorial – Real Python", "https://realpython.com/asyncio"),
        tab(42, "Porto travel guide - Lonely Planet", "https://www.lonelyplanet.com/porto"),
        tab(43, "Carbon fibre road bikes | Canyon", "https://www.canyon.com/road"),
        tab(44, "Hacker News", "https://news.ycombinator.com/"),
    ]

    /// The whole way, on the tabs the tours open with: the grid opening is
    /// enough for an offer, and it's one a person would take.
    @Test(.enabled(if: NLEmbedding.wordEmbedding(for: .english) != nil)) @MainActor
    func realTabsGetAnOfferWorthTaking() async throws {
        let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("AutoTidyVectors-\(UUID().uuidString)"))
        let tabs = Tabs(history: history, restoring: Session.Shape(tabs: Tabs.seedTidy(), active: 0),
                        store: SessionStore(directory: nil), snapshots: Snapshots(directory: nil))
        let defaults = try #require(UserDefaults(suiteName: "AutoTidyVectors-\(UUID().uuidString)"))
        let tidy = AutoTidy(tabs: tabs, engine: TidyEngine(model: { nil }), defaults: defaults, saving: { false },
                            busy: { _ in false }, pause: .zero)
        #expect(tidy.banner() == nil)
        await tidy.work?.value
        let offer = try #require(tidy.offer)
        let titles = offer.ids.compactMap { id in tabs.all.first { $0.id == id }?.title }
        #expect(titles.count >= 3)
        #expect(titles.allSatisfy { $0.localizedCaseInsensitiveContains("thinkpad") } || titles.allSatisfy { $0.contains("Lisbon") })
    }

    @Test(.enabled(if: NLEmbedding.wordEmbedding(for: .english) != nil))
    func tabsAboutAGroupJoinItAndTheRestStayLoose() {
        let vectors = TidyVectors(language: .english)
        for (tab, group) in Self.belong {
            let home = Tidy.home(for: tab, among: Self.groups, embed: vectors.vector, site: { $0 })
            #expect(home == Self.id(group), "\(tab.title)")
        }
        for tab in Self.apart {
            let home = Tidy.home(for: tab, among: Self.groups, embed: vectors.vector, site: { $0 })
            #expect(home == nil, "\(tab.title)")
        }
    }

    /// With the names taken away only the meaning is left, and it places
    /// less: what reads plainly like the group, and nothing that doesn't.
    @Test(.enabled(if: NLEmbedding.wordEmbedding(for: .english) != nil))
    func byMeaningAloneNothingUnrelatedIsPlaced() {
        let vectors = TidyVectors(language: .english)
        let unnamed = Self.groups.map { Tidy.Home(id: $0.id, name: "Group", members: $0.members) }
        let placed = Self.belong.filter { tab, group in
            Tidy.home(for: tab, among: unnamed, embed: vectors.vector, site: { $0 }) == Self.id(group)
        }
        #expect(placed.map(\.0.id) == [22, 23, 26].map(Self.id))
        for tab in Self.apart + Self.belong.map(\.0) {
            let home = Tidy.home(for: tab, among: unnamed, embed: vectors.vector, site: { $0 })
            let right = Self.belong.first { $0.0.id == tab.id }.map { Self.id($0.1) }
            #expect(home == nil || home == right, "\(tab.title)")
        }
    }
}
