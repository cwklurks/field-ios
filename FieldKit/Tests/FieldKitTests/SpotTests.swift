import Foundation
import Testing
@testable import FieldKit

/// A link to a spot on a page: the address with a text directive that names
/// the words that were on screen, short where it can be and never ambiguous
/// where it can help it.
struct SpotTests {
    /// A page of blocks, on screen from word `first.1` of block `first.0`
    /// to word `last.1` of block `last.0`.
    private func reading(_ blocks: [String], first: (Int, Int), last: (Int, Int)) -> Spot.Reading {
        Spot.Reading(blocks: blocks, first: .init(block: first.0, word: first.1), last: .init(block: last.0, word: last.1))
    }

    // MARK: - the directive, written out

    @Test func aTermIsPercentEncodedWithItsDashesCommasAndAmpersands() {
        let directive = TextDirective(start: "tide-pools, salt & fog")
        #expect(directive.fragment == "text=tide%2Dpools%2C%20salt%20%26%20fog")
    }

    @Test func lettersOutsideASCIIAreEncodedAsUTF8() {
        #expect(TextDirective(start: "café 東京").fragment == "text=caf%C3%A9%20%E6%9D%B1%E4%BA%AC")
    }

    @Test func theEndFollowsTheStart() {
        #expect(TextDirective(start: "a b", end: "c d").fragment == "text=a%20b,c%20d")
    }

    @Test func thePrefixAndSuffixCarryTheirDashes() {
        let directive = TextDirective(prefix: "before", start: "a", end: "z", suffix: "after")
        #expect(directive.fragment == "text=before-,a,z,-after")
        #expect(TextDirective(prefix: "before", start: "a").fragment == "text=before-,a")
        #expect(TextDirective(start: "a", suffix: "after").fragment == "text=a,-after")
    }

    // MARK: - the link

    @Test func theLinkIsThePageWithTheDirective() {
        let page = URL(string: "https://example.com/a?b=1")!
        let link = TextDirective(start: "tide pools").link(on: page)
        #expect(link?.absoluteString == "https://example.com/a?b=1#:~:text=tide%20pools")
    }

    @Test func aPlainFragmentIsKept() {
        let page = URL(string: "https://example.com/a#part-2")!
        #expect(TextDirective(start: "x").link(on: page)?.absoluteString == "https://example.com/a#part-2:~:text=x")
    }

    @Test func anOlderDirectiveIsReplaced() {
        let page = URL(string: "https://example.com/a#part:~:text=old%20words")!
        #expect(TextDirective(start: "x").link(on: page)?.absoluteString == "https://example.com/a#part:~:text=x")
        let bare = URL(string: "https://example.com/a#:~:text=old")!
        #expect(TextDirective(start: "x").link(on: bare)?.absoluteString == "https://example.com/a#:~:text=x")
    }

    @Test func thePageWithoutItsDirective() {
        #expect(Spot.page(of: URL(string: "https://example.com/a#:~:text=old")!).absoluteString == "https://example.com/a")
        #expect(Spot.page(of: URL(string: "https://example.com/a#part:~:text=old")!).absoluteString == "https://example.com/a#part")
        #expect(Spot.page(of: URL(string: "https://example.com/a#part")!).absoluteString == "https://example.com/a#part")
    }

    // MARK: - choosing the words

    @Test func aFewWordsOnScreenAreTheWholeDirective() {
        let page = reading(["Menu", "The harbour pilots met at dawn.", "Footer"], first: (1, 0), last: (1, 5))
        #expect(Spot.directive(for: page) == TextDirective(start: "The harbour pilots met at dawn."))
    }

    @Test func aLongPassageIsItsFirstWordsAndItsLast() {
        let page = reading([
            "Entry one. The tide pools were studied for three seasons before anyone wrote it down.",
            "Entry two. The lighthouse keepers kept notebooks and compared them every single spring.",
        ], first: (0, 0), last: (1, 12))
        #expect(Spot.directive(for: page) == TextDirective(start: "Entry one. The tide", end: "them every single spring."))
    }

    /// The words on screen can start and end part way through a block.
    @Test func itStartsAndEndsAtTheWordsOnScreen() {
        let page = reading([
            "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon",
        ], first: (0, 2), last: (0, 17))
        #expect(Spot.directive(for: page) == TextDirective(start: "gamma delta epsilon zeta", end: "omicron pi rho sigma"))
    }

    @Test func aTermNeverRunsPastItsBlock() {
        let page = reading([
            "Short heading",
            "Then a long paragraph follows with plenty of words to end the passage on here.",
        ], first: (0, 0), last: (1, 14))
        #expect(Spot.directive(for: page) == TextDirective(start: "Short heading", end: "the passage on here."))
    }

    // MARK: - uniqueness

    /// A browser takes the first match on the page, so the start grows
    /// until its first match is the one meant.
    @Test func theStartGrowsUntilNothingEarlierMatchesIt() {
        let page = reading([
            "The keepers of the light kept a log.",
            "The keepers of the light kept a second log for the visitors who came by boat in summer.",
        ], first: (1, 0), last: (1, 17))
        let directive = Spot.directive(for: page)
        #expect(directive?.start == "The keepers of the light kept a second")
        #expect(directive?.prefix == nil)
    }

    /// When growing isn't enough, the words before it say which one.
    @Test func aRepeatedStartTakesThePrefixBeforeIt() {
        let row = "Observers kept notebooks and compared them each spring and argued about it"
        let page = reading([
            "Entry 1.", row + " at length in the village hall.",
            "Entry 2.", row + " at length in the harbour office.",
        ], first: (3, 0), last: (3, 17))
        let directive = Spot.directive(for: page)
        #expect(directive?.prefix == "2.")
        #expect(directive?.start == "Observers kept notebooks and")
        #expect(directive?.end == "in the harbour office.")
    }

    /// Matching ignores case, and finds a term inside a longer word's
    /// punctuation, so the check for an earlier match does too.
    @Test func anEarlierMatchInAnotherCaseStillCounts() {
        let page = reading([
            "SALT MARSHES OF THE NORTH, a survey.",
            "Salt marshes of the north were mapped by hand over many slow and careful years.",
        ], first: (1, 0), last: (1, 14))
        #expect(Spot.directive(for: page)?.start == "Salt marshes of the north were")
    }

    /// The end is the first match after the start, so it grows too.
    @Test func theEndGrowsUntilNothingBetweenMatchesIt() {
        let page = reading([
            "It began with a long survey of the coast and it ended with a short survey of the coast",
        ], first: (0, 0), last: (0, 18))
        let directive = Spot.directive(for: page)
        #expect(directive?.start == "It began with a")
        #expect(directive?.end == "short survey of the coast")
    }

    @Test func aRepeatedEndTakesTheSuffixAfterIt() {
        let page = reading([
            "First the long opening line of the passage that is on screen goes here, then",
            "one two three four five six seven eight",
            "one two three four five six seven eight",
            "Afterword",
        ], first: (0, 0), last: (2, 7))
        let directive = Spot.directive(for: page)
        #expect(directive?.end == "five six seven eight")
        #expect(directive?.suffix == "Afterword")
    }

    // MARK: - nothing to say

    @Test func noWordsIsNoDirective() {
        #expect(Spot.directive(for: reading([], first: (0, 0), last: (0, 0))) == nil)
        #expect(Spot.directive(for: reading(["one two"], first: (0, 5), last: (0, 6))) == nil)
        #expect(Spot.directive(for: reading(["one two", "three"], first: (1, 0), last: (0, 1))) == nil)
    }

    @Test func oneWordIsEnough() {
        #expect(Spot.directive(for: reading(["Hello"], first: (0, 0), last: (0, 0))) == TextDirective(start: "Hello"))
    }
}
