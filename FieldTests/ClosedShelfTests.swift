import FieldKit
import Foundation
import Testing
import UIKit
@testable import Field

/// The closed tabs' cards: what each says, and when there's a way in.
@MainActor struct ClosedShelfTests {
    private let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("ClosedShelfTests-\(UUID().uuidString)"))

    private func tabs(_ entries: [Session.Entry]) -> Tabs {
        Tabs(history: history, restoring: Session.Shape(tabs: entries, active: 0),
             store: SessionStore(directory: nil), snapshots: Snapshots(directory: nil))
    }

    @Test func aCardSaysThePagesTitleAndItsSitesLetter() {
        let entry = Session.Entry(url: "https://www.example.com/tides", title: "Tide tables")
        let card = ClosedCard.cards([entry])[0]
        #expect(card == ClosedCard(id: entry.id, title: "Tide tables", letter: "E"))
    }

    @Test func aPageWithNoTitleIsCalledByItsSite() {
        let cards = ClosedCard.cards([
            Session.Entry(url: "https://www.example.com/tides", title: ""),
            Session.Entry(url: "http://127.0.0.1:8080/", title: ""),
        ])
        #expect(cards.map(\.title) == ["example.com", "127.0.0.1"])
        // An address by number has no letter, as on its card in the grid.
        #expect(cards.map(\.letter) == ["E", nil])
    }

    @Test func theWayInIsThereOnlyWhileSomethingIsClosed() {
        let tabs = tabs([Session.Entry(url: "https://example.com/a", title: "A"), Session.Entry(url: "https://example.com/b", title: "B")])
        #expect(ClosedShelf.action(for: tabs) == nil)
        tabs.close(tabs.all[1])
        #expect(ClosedShelf.action(for: tabs)?.title == "Recently Closed")
        #expect(ClosedShelf.action(for: tabs, title: "Show All")?.title == "Show All")
        tabs.reopen()
        #expect(ClosedShelf.action(for: tabs) == nil)
    }
}
