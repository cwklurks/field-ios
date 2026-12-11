import Foundation
import Testing
@testable import FieldKit

/// Automatic Tidy's placement: a tab that has just settled joins a group
/// only when it clearly belongs there. No one reviews this before it
/// happens, so the bar is higher than "Add similar tabs", and a tab between
/// two groups stays loose.
struct TidyHomeTests {
    static let id = TidyTests.id

    func tab(_ n: Int, _ title: String, _ url: String) -> TabInfo {
        TabInfo(id: Self.id(n), title: title, url: URL(string: url)!)
    }

    func group(_ n: Int, _ name: String, _ members: [TabInfo]) -> Tidy.Home {
        Tidy.Home(id: Self.id(100 + n), name: name, members: members)
    }

    func home(_ tab: TabInfo, _ groups: [Tidy.Home]) -> UUID? {
        Tidy.home(for: tab, among: groups, embed: TidyTests.embed, site: TidyTests.site)
    }

    var trip: Tidy.Home {
        group(1, "Lisbon trip", [tab(1, "Flights to Lisbon", "https://a.com/"), tab(2, "Lisbon hotel", "https://b.com/")])
    }

    var baking: Tidy.Home {
        group(2, "Baking", [tab(3, "Sourdough recipe", "https://c.com/"), tab(4, "Bread recipe", "https://d.com/")])
    }

    @Test func joinsTheGroupAboutTheSameThing() {
        #expect(home(tab(9, "Lisbon trip ideas", "https://e.com/"), [baking, trip]) == trip.id)
        #expect(home(tab(9, "Cake recipe", "https://e.com/"), [baking, trip]) == baking.id)
    }

    @Test func staysLooseWhenNothingFits() {
        #expect(home(tab(9, "Swift testing", "https://e.com/"), [trip, baking]) == nil)
        #expect(home(tab(9, "Lisbon trip ideas", "https://e.com/"), []) == nil)
    }

    /// As near one group as another, it isn't clearly either's.
    @Test func betweenTwoGroupsItStaysLoose() {
        #expect(home(tab(9, "Hotel cake", "https://e.com/"), [trip, baking]) == nil)
    }

    /// A group named for its site takes that site's pages, whatever they say.
    @Test func aSiteGroupTakesItsSite() {
        let github = group(3, "GitHub", [tab(5, "Swift repo", "https://github.com/a"), tab(6, "Swift issues", "https://github.com/b")])
        #expect(home(tab(9, "Pull request", "https://github.com/c"), [trip, github]) == github.id)
        #expect(home(tab(9, "Pull request", "https://gitlab.com/c"), [trip, github]) == nil)
    }

    /// Renamed, or about one thing on a site, a group is its topic: another
    /// page on the site joins only if it's about that too.
    @Test func aTopicGroupOnOneSiteNeedsTheTopic() {
        let videos = group(4, "Sourdough", [
            tab(5, "Sourdough bread", "https://youtube.com/watch?v=1"),
            tab(6, "Bread recipe", "https://youtube.com/watch?v=2"),
        ])
        #expect(home(tab(9, "Swift testing", "https://youtube.com/watch?v=3"), [videos]) == nil)
        #expect(home(tab(9, "Cake recipe", "https://youtube.com/watch?v=4"), [videos]) == videos.id)
    }

    /// One tab is too little to say what a group is about.
    @Test func aGroupOfOneIsTooThin() {
        let thin = group(6, "Lisbon trip", [tab(1, "Flights to Lisbon", "https://a.com/")])
        #expect(home(tab(9, "Lisbon hotel", "https://b.com/"), [thin]) == nil)
    }

    @Test func aTitleWithNoVectorStaysLoose() {
        #expect(home(tab(9, "nomodel", "https://e.com/"), [trip]) == nil)
    }

    // MARK: - by a word of the group's name

    var laptops: Tidy.Home {
        group(7, "ThinkPad shopping", [
            tab(1, "ThinkPad X1 Carbon Gen 13 | Lenovo US", "https://lenovo.com/x1"),
            tab(2, "Lenovo ThinkPad X1 Carbon G13 review - Notebookcheck", "https://notebookcheck.net/x1"),
            tab(3, "X1 Carbon vs T14s, which one? : r/thinkpad", "https://reddit.com/r/thinkpad/1"),
        ])
    }

    /// No vectors here: what's left is the word.
    func worded(_ tab: TabInfo, _ groups: [Tidy.Home]) -> UUID? {
        Tidy.home(for: tab, among: groups, embed: { _ in nil }, site: TidyTests.site)
    }

    /// The name says what the group is about. A tab whose title has a word
    /// of it that most of the group's titles have too belongs there, even
    /// where the word vectors don't know the word.
    @Test func aWordOfTheNameThatTheGroupSharesPlacesATab() {
        #expect(worded(tab(9, "ThinkPad T14s Gen 6 review - The Verge", "https://theverge.com/t14s"), [laptops, trip]) == laptops.id)
        // Plural or not, it's the same word.
        #expect(worded(tab(9, "The best ThinkPads of the year", "https://wired.com/t"), [laptops]) == laptops.id)
    }

    /// A word of the tab that isn't in the name, or one of the name that
    /// the group's own tabs don't share, says nothing.
    @Test func aWordOutsideTheNameOrTheGroupDoesNot() {
        #expect(worded(tab(9, "Carbon fibre bike review", "https://bikes.com/c"), [laptops]) == nil)
        #expect(worded(tab(9, "Christmas shopping list", "https://shop.com/c"), [laptops]) == nil)
        let two = group(8, "Lisbon trip", [tab(1, "Flights to Lisbon", "https://a.com/"), tab(2, "Alfama hotel", "https://b.com/")])
        #expect(worded(tab(9, "Lisbon weather", "https://c.com/"), [two]) == nil)
    }

    @Test func aWordOfTwoGroupsNamesPlacesNothing() {
        let other = group(9, "ThinkPad repairs", [
            tab(4, "ThinkPad keyboard replacement", "https://ifixit.com/a"),
            tab(5, "ThinkPad hinge repair", "https://ifixit.com/b"),
        ])
        #expect(worded(tab(9, "ThinkPad T14s Gen 6 review", "https://theverge.com/t14s"), [laptops, other]) == nil)
    }

    /// Already in the group, there's nowhere to move it.
    @Test func aMemberIsLeftAlone() {
        #expect(home(trip.members[0], [trip]) == nil)
    }
}
