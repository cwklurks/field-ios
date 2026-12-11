// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import Testing
@testable import FieldKit

/// A saved page's copy on the phone: what its file is called, what it
/// takes, and which one opens.
struct OfflineCopyTests {
    let one = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    let two = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

    @Test func aCopyIsAFileNamedForItsPage() {
        let copy = OfflineCopy(id: one, kind: .page, bytes: 10)
        #expect(copy.fileName == "11111111-1111-1111-1111-111111111111.webarchive")
        #expect(OfflineCopy.fileName(id: one, kind: .pdf) == "11111111-1111-1111-1111-111111111111.pdf")
        #expect(OfflineCopy.fileName(id: one, kind: .clean) == "11111111-1111-1111-1111-111111111111.html")
    }

    @Test func aFileNameSaysWhoseCopyItIs() throws {
        for kind in OfflineCopy.Kind.allCases {
            let read = try #require(OfflineCopy.parse(fileName: OfflineCopy.fileName(id: one, kind: kind)))
            #expect(read.id == one)
            #expect(read.kind == kind)
        }
    }

    @Test func anythingElseInTheFolderIsNoCopy() {
        #expect(OfflineCopy.parse(fileName: "notes.txt") == nil)
        #expect(OfflineCopy.parse(fileName: "11111111-1111-1111-1111-111111111111.zip") == nil)
        #expect(OfflineCopy.parse(fileName: "11111111-1111-1111-1111-111111111111.pdf.part") == nil)
        #expect(OfflineCopy.parse(fileName: ".DS_Store") == nil)
        #expect(OfflineCopy.parse(fileName: "") == nil)
    }

    @Test func aSizeReadsAsFilesSaysIt() {
        #expect(OfflineCopy.size(0) == "1 KB")
        #expect(OfflineCopy.size(340_000) == "340 KB")
        #expect(OfflineCopy.size(999_400) == "999 KB")
        #expect(OfflineCopy.size(999_600) == "1.0 MB")
        #expect(OfflineCopy.size(1_240_000) == "1.2 MB")
        #expect(OfflineCopy.size(9_960_000) == "10 MB")
        #expect(OfflineCopy.size(48_300_000) == "48 MB")
        #expect(OfflineCopy.size(2_100_000_000) == "2.1 GB")
    }

    @Test func thePDFOpensBeforeThePageAndThePageBeforeReaders() {
        var shelf = OfflineShelf()
        #expect(shelf.copy(for: one) == nil)
        #expect(!shelf.has(one))
        shelf.add(OfflineCopy(id: one, kind: .clean, bytes: 5))
        #expect(shelf.copy(for: one)?.kind == .clean)
        shelf.add(OfflineCopy(id: one, kind: .page, bytes: 50))
        #expect(shelf.copy(for: one)?.kind == .page)
        shelf.add(OfflineCopy(id: one, kind: .pdf, bytes: 500))
        #expect(shelf.copy(for: one)?.kind == .pdf)
        #expect(shelf.has(one))
    }

    @Test func aNewCopyOfAKindTakesTheOldOnesPlace() {
        var shelf = OfflineShelf([OfflineCopy(id: one, kind: .page, bytes: 50)])
        shelf.add(OfflineCopy(id: one, kind: .page, bytes: 80))
        #expect(shelf.copies[one] == [OfflineCopy(id: one, kind: .page, bytes: 80)])
    }

    @Test func theShelfCountsPagesAndBytes() {
        let shelf = OfflineShelf([
            OfflineCopy(id: one, kind: .page, bytes: 50),
            OfflineCopy(id: one, kind: .clean, bytes: 5),
            OfflineCopy(id: two, kind: .pdf, bytes: 500),
        ])
        #expect(shelf.count == 2)
        #expect(shelf.bytes == 555)
        #expect(shelf.bytes(for: one) == 55)
        #expect(shelf.bytes(for: UUID()) == 0)
    }

    @Test func removingAPageHandsBackItsCopies() {
        var shelf = OfflineShelf([
            OfflineCopy(id: one, kind: .page, bytes: 50),
            OfflineCopy(id: one, kind: .clean, bytes: 5),
            OfflineCopy(id: two, kind: .pdf, bytes: 500),
        ])
        #expect(Set(shelf.remove(one).map(\.kind)) == [.page, .clean])
        #expect(!shelf.has(one))
        #expect(shelf.count == 1)
        #expect(shelf.remove(one).isEmpty)
    }

    @Test func aCopyWhoseSavedPageIsGoneIsAnOrphan() {
        let shelf = OfflineShelf([
            OfflineCopy(id: one, kind: .page, bytes: 50),
            OfflineCopy(id: two, kind: .pdf, bytes: 500),
        ])
        #expect(shelf.orphans(keeping: [one, two]).isEmpty)
        #expect(shelf.orphans(keeping: [one]) == [OfflineCopy(id: two, kind: .pdf, bytes: 500)])
    }
}
