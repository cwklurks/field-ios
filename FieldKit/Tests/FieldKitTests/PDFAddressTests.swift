// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import Testing
@testable import FieldKit

/// The reader's own address for a PDF, and the PDF's real one inside it.
struct PDFAddressTests {
    func url(_ text: String) -> URL { URL(string: text)! }

    @Test func aPDFIsKnownByItsType() {
        #expect(PDFAddress.isPDF(mime: "application/pdf"))
        #expect(PDFAddress.isPDF(mime: "Application/PDF; qs=0.9"))
        #expect(PDFAddress.isPDF(mime: "application/x-pdf"))
        #expect(!PDFAddress.isPDF(mime: "text/html"))
        #expect(!PDFAddress.isPDF(mime: "application/octet-stream"))
        #expect(!PDFAddress.isPDF(mime: nil))
    }

    /// Whatever the address holds comes back as it went in.
    @Test func theRealAddressComesBackWhole() throws {
        let addresses = [
            "https://example.com/paper.pdf",
            "http://127.0.0.1:8080/a%20b/paper.pdf?x=1&y=two+three#page=4",
            "https://example.com/dl?file=a/b.pdf&sig=Zm9v%2Bbar%3D%3D",
            "https://ex\u{00E4}mple.com/s\u{00F6}k.pdf",
        ]
        for address in addresses {
            let real = url(address)
            let inner = try #require(PDFAddress.inner(for: real))
            #expect(inner.scheme == "field-pdf")
            #expect(PDFAddress.isInner(inner))
            #expect(PDFAddress.real(inner) == real)
            #expect(PDFAddress.shown(inner) == real)
        }
    }

    @Test func onlyAWebAddressGetsOne() {
        #expect(PDFAddress.inner(for: url("file:///private/var/a.pdf")) == nil)
        #expect(PDFAddress.inner(for: url("data:application/pdf;base64,AAAA")) == nil)
        #expect(PDFAddress.inner(for: url("field-pdf://read/?u=https%3A%2F%2Fexample.com")) == nil)
    }

    /// A page could write one of these itself: it only ever names a web
    /// address, never a file or a script.
    @Test func onlyAWebAddressComesOut() {
        #expect(PDFAddress.real(url("field-pdf://read/?u=file%3A%2F%2F%2Fetc%2Fpasswd")) == nil)
        #expect(PDFAddress.real(url("field-pdf://read/?u=javascript%3Aalert(1)")) == nil)
        #expect(PDFAddress.real(url("field-pdf://read/")) == nil)
        #expect(PDFAddress.real(url("field-pdf://read/?u=")) == nil)
        #expect(PDFAddress.real(url("https://example.com/?u=https%3A%2F%2Fother.example")) == nil)
        #expect(PDFAddress.real(nil) == nil)
    }

    @Test func anyOtherAddressIsShownAsItIs() {
        #expect(PDFAddress.shown(url("https://example.com/a")) == url("https://example.com/a"))
        #expect(PDFAddress.shown(nil) == nil)
        #expect(!PDFAddress.isInner(url("https://example.com/a.pdf")))
    }

    @Test func aPDFIsCalledByItsFile() {
        #expect(PDFAddress.name(for: url("https://example.com/papers/Attention%20Is%20All.pdf")) == "Attention Is All")
        #expect(PDFAddress.name(for: url("https://example.com/papers/report.PDF?x=1")) == "report")
        #expect(PDFAddress.name(for: url("https://arxiv.org/pdf/1706.03762")) == "1706.03762")
        #expect(PDFAddress.name(for: url("https://www.example.com/")) == "example.com")
        #expect(PDFAddress.name(for: url("https://example.com")) == "example.com")
    }

    @Test func thePlaceIsSaidOnlyWhenThereIsMoreThanOnePage() {
        #expect(PDFAddress.place(page: 3, of: 12) == "3 of 12")
        #expect(PDFAddress.place(page: 1, of: 2) == "1 of 2")
        #expect(PDFAddress.place(page: 1, of: 1) == nil)
        #expect(PDFAddress.place(page: 0, of: 0) == nil)
        #expect(PDFAddress.place(page: 14, of: 12) == "12 of 12")
    }
}
