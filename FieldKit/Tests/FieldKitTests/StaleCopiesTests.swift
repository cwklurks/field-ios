import Foundation
import Testing
@testable import FieldKit

/// "This page is open twice": the other open tabs showing the page a tab
/// has just settled on, by the stale rule's own idea of the same page.
struct StaleCopiesTests {
    static let id = TidyTests.id

    func tab(_ n: Int, _ url: String, title: String = "") -> Stale.Tab {
        Stale.Tab(id: Self.id(n), url: url, title: title, viewed: nil)
    }

    @Test func theOtherTabsAtTheAddress() {
        let tabs = [tab(1, "https://a.com/x"), tab(2, "https://b.com/"), tab(3, "https://a.com/x"), tab(4, "https://a.com/x")]
        #expect(Stale.copies(of: Self.id(3), in: tabs) == [Self.id(1), Self.id(4)])
        #expect(Stale.copies(of: Self.id(2), in: tabs).isEmpty)
    }

    /// Tracking parameters, the host's case and a bare slash don't make a new page.
    @Test func theSamePageHoweverItWasReached() {
        let tabs = [tab(1, "https://A.com/"), tab(2, "https://a.com?utm_source=news")]
        #expect(Stale.copies(of: Self.id(2), in: tabs) == [Self.id(1)])
    }

    @Test func anotherPageOnTheSiteIsNoCopy() {
        let tabs = [tab(1, "https://a.com/x"), tab(2, "https://a.com/y"), tab(3, "https://a.com/x?page=2")]
        #expect(Stale.copies(of: Self.id(1), in: tabs).isEmpty)
    }

    /// A hash route is a page of its own; a plain anchor isn't, when the title agrees.
    @Test func routesApartAnchorsTogether() {
        let routes = [tab(1, "https://mail.com/#/inbox", title: "Mail"), tab(2, "https://mail.com/#/sent", title: "Mail")]
        #expect(Stale.copies(of: Self.id(1), in: routes).isEmpty)
        let anchors = [tab(1, "https://doc.com/#intro", title: "Doc"), tab(2, "https://doc.com/#usage", title: "Doc")]
        #expect(Stale.copies(of: Self.id(1), in: anchors) == [Self.id(2)])
    }

    @Test func aBlankTabHasNoCopies() {
        let tabs = [tab(1, ""), tab(2, "")]
        #expect(Stale.copies(of: Self.id(1), in: tabs).isEmpty)
        #expect(Stale.copies(of: Self.id(9), in: tabs).isEmpty)
    }
}
