// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import Testing
@testable import FieldKit

/// The page you were on in each PDF.
struct PDFPlacesTests {
    func url(_ text: String) -> URL { URL(string: text)! }
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aPDFNotReadBeforeHasNoPlace() {
        #expect(PDFPlaces().page(for: url("https://example.com/a.pdf")) == nil)
    }

    @Test func thePageIsRememberedByAddress() {
        var places = PDFPlaces()
        places.remember(url("https://example.com/a.pdf"), page: 6, now: now)
        places.remember(url("https://example.com/b.pdf"), page: 2, now: now + 1)
        #expect(places.page(for: url("https://example.com/a.pdf")) == 6)
        #expect(places.page(for: url("https://example.com/b.pdf")) == 2)
        // The same PDF, as Saved counts addresses: the www and the fragment aside.
        #expect(places.page(for: url("http://www.example.com/a.pdf#page=2")) == 6)
    }

    @Test func aLaterPageTakesTheEarliersPlace() {
        var places = PDFPlaces()
        places.remember(url("https://example.com/a.pdf"), page: 6, now: now)
        places.remember(url("https://example.com/a.pdf"), page: 9, now: now + 1)
        #expect(places.page(for: url("https://example.com/a.pdf")) == 9)
        #expect(places.places.count == 1)
    }

    /// Back at the start there's nothing to keep.
    @Test func theFirstPageIsNoPlace() {
        var places = PDFPlaces()
        places.remember(url("https://example.com/a.pdf"), page: 6, now: now)
        places.remember(url("https://example.com/a.pdf"), page: 0, now: now + 1)
        #expect(places.page(for: url("https://example.com/a.pdf")) == nil)
        #expect(places.places.isEmpty)
    }

    @Test func onlySoManyAreKeptAndTheOldestGo() {
        var places = PDFPlaces()
        for index in 0..<(PDFPlaces.limit + 5) {
            places.remember(url("https://example.com/\(index).pdf"), page: 1, now: now + Double(index))
        }
        #expect(places.places.count == PDFPlaces.limit)
        #expect(places.page(for: url("https://example.com/0.pdf")) == nil)
        #expect(places.page(for: url("https://example.com/5.pdf")) == 1)
        #expect(places.page(for: url("https://example.com/\(PDFPlaces.limit + 4).pdf")) == 1)
    }

    @Test func clearingHistoryForgetsThePlacesSinceThen() {
        var places = PDFPlaces()
        places.remember(url("https://example.com/old.pdf"), page: 3, now: now - 7200)
        places.remember(url("https://example.com/new.pdf"), page: 4, now: now - 60)
        places.forget(since: now - 3600)
        #expect(places.page(for: url("https://example.com/old.pdf")) == 3)
        #expect(places.page(for: url("https://example.com/new.pdf")) == nil)
        places.forget()
        #expect(places.places.isEmpty)
    }

    @Test func theFileComesBackAsItWent() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("places-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        var places = PDFPlaces()
        places.remember(url("https://example.com/a.pdf"), page: 6, now: now)
        places.remember(url("https://example.com/b.pdf"), page: 2, now: now + 1)
        try places.save(to: file)
        #expect(PDFPlaces.load(from: file) == places)
    }

    @Test func noFileOrABadOneIsNothingRemembered() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("places-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(PDFPlaces.load(from: file) == PDFPlaces())
        try Data("not a list".utf8).write(to: file)
        #expect(PDFPlaces.load(from: file) == PDFPlaces())
    }
}
