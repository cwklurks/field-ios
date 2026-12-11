import Foundation
import Testing
@testable import FieldKit

/// Automatic Tidy's own rules: which group is worth offering, and which
/// tabs it must leave alone because a person put them where they are.
struct TidyAutoTests {
    static let id = TidyTests.id

    func group(_ name: String, _ ids: [Int]) -> TidyGroup {
        TidyGroup(name: name, ids: ids.map(Self.id))
    }

    // MARK: - what to offer

    @Test func twoTabsAreNotEnoughToOffer() {
        #expect(Tidy.Auto.pick([group("Trip", [1, 2])], fresh: []) == nil)
        #expect(Tidy.Auto.pick([], fresh: []) == nil)
    }

    @Test func theBiggestGroupIsOffered() {
        let groups = [group("Trip", [1, 2, 3]), group("Baking", [4, 5, 6, 7])]
        #expect(Tidy.Auto.pick(groups, fresh: [])?.name == "Baking")
    }

    /// The group the tab just opened belongs to is the one on the person's mind.
    @Test func aGroupWithATabJustOpenedComesFirst() {
        let groups = [group("Baking", [4, 5, 6, 7]), group("Trip", [1, 2, 3]), group("Pair", [8, 9])]
        #expect(Tidy.Auto.pick(groups, fresh: [Self.id(2)])?.name == "Trip")
        #expect(Tidy.Auto.pick(groups, fresh: [Self.id(9)])?.name == "Baking")
    }

    @Test func aTieGoesToTheFirst() {
        let groups = [group("Trip", [1, 2, 3]), group("Baking", [4, 5, 6])]
        #expect(Tidy.Auto.pick(groups, fresh: [])?.name == "Trip")
    }

    // MARK: - hands off

    func grouping(_ membership: [Int: Int]) -> Session.Grouping {
        let groups = Set(membership.values).sorted().map { Session.Group(id: Self.id(100 + $0), name: "G\($0)") }
        return Session.Grouping(groups: groups, membership: Dictionary(
            uniqueKeysWithValues: membership.map { (Self.id($0.key), Self.id(100 + $0.value)) }))
    }

    @Test func nothingIsOffLimitsAtFirst() {
        #expect(Tidy.Auto.Hands().allows(Self.id(1)))
    }

    /// Grouped, ungrouped or moved by a person, a tab is theirs from then on.
    @Test func aTabMovedByHandIsLeftAlone() {
        var hands = Tidy.Auto.Hands()
        hands.moved(from: grouping([1: 1, 2: 1, 3: 2]), to: grouping([2: 1, 3: 1, 4: 2]))
        #expect(!hands.allows(Self.id(1)))   // ungrouped
        #expect(hands.allows(Self.id(2)))    // where it was
        #expect(!hands.allows(Self.id(3)))   // moved
        #expect(!hands.allows(Self.id(4)))   // grouped
    }

    @Test func aDeclinedOfferLeavesItsTabsAlone() {
        var hands = Tidy.Auto.Hands()
        hands.declined([Self.id(1), Self.id(2)])
        #expect(!hands.allows(Self.id(1)))
        #expect(hands.allows(Self.id(3)))
    }

    /// A closed tab's id is nothing to keep.
    @Test func onlyOpenTabsAreRemembered() {
        var hands = Tidy.Auto.Hands()
        hands.declined([Self.id(1), Self.id(2)])
        hands.keep(only: [Self.id(2), Self.id(3)])
        #expect(hands.off == [Self.id(2)])
    }

    /// Kept as ids and nothing else: no address, no title.
    @Test func itIsKeptAsIdsAlone() {
        var hands = Tidy.Auto.Hands()
        hands.declined([Self.id(2), Self.id(1)])
        #expect(hands.stored == [Self.id(1).uuidString, Self.id(2).uuidString])
        #expect(Tidy.Auto.Hands(stored: hands.stored + ["not an id"]) == hands)
    }
}
