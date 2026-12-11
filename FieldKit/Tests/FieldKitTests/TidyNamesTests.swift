import Foundation
import Testing
@testable import FieldKit

/// A group's name, however it was made, in one plain style: sentence case,
/// names and acronyms as the pages write them, no filler at the end.
struct TidyNamesTests {
    func polish(_ name: String, _ titles: [String] = []) -> String {
        Tidy.polish(name, titles: titles)
    }

    @Test func theFirstWordIsCapitalised() {
        #expect(polish("lisbon trip") == "Lisbon trip")
        #expect(polish("baking") == "Baking")
    }

    /// The rules write "Lisbon Flights" and a model may write "Lisbon Trip".
    @Test func everydayWordsAfterTheFirstAreLowercase() {
        #expect(polish("Lisbon Trip") == "Lisbon trip")
        #expect(polish("Lisbon Flights") == "Lisbon flights")
        #expect(polish("Bread Recipe") == "Bread recipe")
        #expect(polish("Swift Code") == "Swift code")
    }

    /// A word nothing says is an everyday one may be a name.
    @Test func aWordThatMayBeANameIsKept() {
        #expect(polish("New York") == "New York")
        #expect(polish("Trip Lisbon", ["Planning a trip to Lisbon in spring"]) == "Trip Lisbon")
    }

    /// Lowercase in a title is how the pages themselves write it.
    @Test func thePagesSayWhatIsAnEverydayWord() {
        #expect(polish("Sourdough Starter", ["How to feed a sourdough starter"]) == "Sourdough starter")
        #expect(polish("Gpu Benchmarks", ["Best GPU benchmarks 2026", "GPU prices are falling"]) == "GPU benchmarks")
    }

    @Test func aWordWithAShapeOfItsOwnKeepsIt() {
        #expect(polish("GitHub") == "GitHub")
        #expect(polish("iPhone cases") == "iPhone cases")
        #expect(polish("r/thinkpad") == "r/thinkpad")
        #expect(polish("example.com") == "example.com")
        #expect(polish("C++ tips") == "C++ tips")
        #expect(polish("Swift 6") == "Swift 6")
    }

    /// The rules lowercase every word before they count it.
    @Test func thePagesGiveANameItsShapeBack() {
        let titles = ["ThinkPad X1 Carbon Gen 13 | Lenovo US", "Best ThinkPad docks", "X1 Carbon review"]
        #expect(polish("Thinkpad Carbon", titles) == "ThinkPad Carbon")
    }

    @Test func shoutingIsCalmed() {
        #expect(polish("LISBON TRIP") == "Lisbon trip")
        #expect(polish("NBA SCORES") == "NBA scores")
    }

    @Test func fillerAtTheEndGoes() {
        #expect(polish("Lisbon trip tabs") == "Lisbon trip")
        #expect(polish("Planning the") == "Planning")
        #expect(polish("Baking and") == "Baking")
        #expect(polish("Tabs") == "Tabs")
    }

    @Test func spacesAreTidiedAndTheLimitHolds() {
        #expect(polish("  lisbon   trip ") == "Lisbon trip")
        #expect(polish("Supercalifragilisticexpialidocious").count <= Tidy.nameLimit)
        #expect(polish("") == "")
    }

    /// Polishing twice changes nothing more.
    @Test func itSettles() {
        for name in ["Lisbon Trip", "LISBON TRIP", "Thinkpad Carbon", "r/thinkpad", "Lisbon trip tabs"] {
            let once = polish(name, ["ThinkPad X1 Carbon"])
            #expect(polish(once, ["ThinkPad X1 Carbon"]) == once)
        }
    }
}
