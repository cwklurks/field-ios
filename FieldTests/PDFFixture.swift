// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

// What the PDF tests share: a small PDF written out by hand, so the loopback
// server, which answers in text, can serve it. No tests of its own.

/// A PDF of `pages` pages, each saying "Page N of the paper" and its own
/// word, with a title, and an outline of one entry a page when asked for.
nonisolated enum PDFFixture {
    static let words = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel"]

    static func paper(pages: Int = 5, title: String = "Field Test Paper", outline: Bool = true) -> String {
        var objects: [String] = []
        // 1 the catalog, 2 the pages, 3 the font, 4 the info; then a page
        // and its contents for each, then the outline and its entries.
        let firstPage = 5
        let outlineRoot = firstPage + pages * 2
        let kids = (0..<pages).map { "\(firstPage + $0 * 2) 0 R" }.joined(separator: " ")
        objects.append("<< /Type /Catalog /Pages 2 0 R\(outline ? " /Outlines \(outlineRoot) 0 R" : "") >>")
        objects.append("<< /Type /Pages /Kids [\(kids)] /Count \(pages) >>")
        objects.append("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")
        objects.append("<< /Title (\(title)) >>")
        for page in 0..<pages {
            let number = firstPage + page * 2
            objects.append("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents \(number + 1) 0 R "
                + "/Resources << /Font << /F1 3 0 R >> >> >>")
            let word = words[page % words.count]
            let text = "BT /F1 28 Tf 72 700 Td (Page \(page + 1) of the paper) Tj 0 -40 Td (\(word)) Tj ET"
            objects.append("<< /Length \(text.utf8.count) >>\nstream\n\(text)\nendstream")
        }
        if outline {
            let first = outlineRoot + 1
            objects.append("<< /Type /Outlines /First \(first) 0 R /Last \(first + pages - 1) 0 R /Count \(pages) >>")
            for page in 0..<pages {
                var entry = "<< /Title (Section \(page + 1)) /Parent \(outlineRoot) 0 R "
                    + "/Dest [\(firstPage + page * 2) 0 R /Fit]"
                if page > 0 { entry += " /Prev \(first + page - 1) 0 R" }
                if page < pages - 1 { entry += " /Next \(first + page + 1) 0 R" }
                objects.append(entry + " >>")
            }
        }
        var out = "%PDF-1.4\n"
        var offsets: [Int] = []
        for (index, object) in objects.enumerated() {
            offsets.append(out.utf8.count)
            out += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        let xref = out.utf8.count
        out += "xref\n0 \(objects.count + 1)\n0000000000 65535 f \n"
        for offset in offsets { out += String(format: "%010d 00000 n \n", offset) }
        out += "trailer\n<< /Size \(objects.count + 1) /Root 1 0 R /Info 4 0 R >>\nstartxref\n\(xref)\n%%EOF\n"
        return out
    }
}
