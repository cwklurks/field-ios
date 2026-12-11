// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

/// A PDF from the web is read in Field's own reader, over a page of
/// Field's kept at an address of its own: the list a tab goes back and
/// forward through then holds the PDF like any page. This is that address,
/// and the PDF's real one inside it, which is the only one ever shown.
public enum PDFAddress {
    public static let scheme = "field-pdf"

    /// Whether a response is a PDF, by the type the site gave it.
    public static func isPDF(mime: String?) -> Bool {
        guard let type = mime?.split(separator: ";").first else { return false }
        return ["application/pdf", "application/x-pdf"].contains(type.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// The reader's address for a PDF on the web. Nil for anything else.
    public static func inner(for url: URL) -> URL? {
        guard ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil else { return nil }
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "read"
        parts.path = "/"
        parts.queryItems = [URLQueryItem(name: "u", value: url.absoluteString)]
        // Left as it is, a plus could be read back as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url
    }

    /// The PDF a reader's address is for. Nil for any other address, and for
    /// one holding anything but a web address, whoever wrote it.
    public static func real(_ url: URL?) -> URL? {
        guard let url, url.scheme?.lowercased() == scheme,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let text = parts.queryItems?.first(where: { $0.name == "u" })?.value,
              let real = URL(string: text),
              ["http", "https"].contains(real.scheme?.lowercased()), real.host() != nil else { return nil }
        return real
    }

    public static func isInner(_ url: URL?) -> Bool {
        url?.scheme?.lowercased() == scheme
    }

    /// What to show and keep for an address: a reader's becomes its PDF's.
    public static func shown(_ url: URL?) -> URL? {
        real(url) ?? url
    }

    /// What a PDF is called before it's open, or when it has no title of its
    /// own: its file's name without the ending, or its site.
    public static func name(for url: URL) -> String {
        var last = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        if last.lowercased().hasSuffix(".pdf") { last.removeLast(4) }
        last = last.trimmingCharacters(in: .whitespaces)
        if !last.isEmpty, last != "/" { return last }
        let host = url.host() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// "3 of 12", for the bar. Nil for a PDF of one page, which has nowhere
    /// else to be.
    public static func place(page: Int, of pages: Int) -> String? {
        guard pages > 1, page >= 1 else { return nil }
        return "\(min(page, pages)) of \(pages)"
    }
}
