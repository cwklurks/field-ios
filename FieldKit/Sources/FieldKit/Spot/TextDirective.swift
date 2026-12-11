import Foundation

// A text directive: the part of an address after ":~:" that names words on
// the page, so a browser scrolls to them and marks them
// (https://wicg.github.io/scroll-to-text-fragment/). Safari, Chrome and
// Firefox all read it, and so does the web view Field is built on.
//
//     https://example.com/page#:~:text=before-,first words,last words,-after
//
// `start` alone is an exact match. With `end`, the match runs from the
// first `start` on the page to the first `end` after it. `prefix` and
// `suffix` aren't marked: they only say which match is meant.

public struct TextDirective: Equatable, Sendable {
    public var prefix: String?
    public var start: String
    public var end: String?
    public var suffix: String?

    public init(prefix: String? = nil, start: String, end: String? = nil, suffix: String? = nil) {
        self.prefix = prefix
        self.start = start
        self.end = end
        self.suffix = suffix
    }

    /// What follows ":~:" in the address.
    public var fragment: String {
        var terms: [String] = []
        if let prefix { terms.append(Self.encoded(prefix) + "-") }
        terms.append(Self.encoded(start))
        if let end { terms.append(Self.encoded(end)) }
        if let suffix { terms.append("-" + Self.encoded(suffix)) }
        return "text=" + terms.joined(separator: ",")
    }

    /// `page` with this directive, in place of any it had. Its own fragment
    /// (#part-2) stays in front, as the directive's syntax has it.
    public func link(on page: URL) -> URL? {
        let plain = Spot.page(of: page).absoluteString
        return URL(string: plain + (plain.contains("#") ? "" : "#") + Spot.delimiter + fragment)
    }

    /// Letters, digits and the three marks that mean nothing to a
    /// directive. "-", "," and "&" are its own syntax, so they're encoded
    /// with everything else.
    private static let plain = CharacterSet(charactersIn:
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._~")

    private static func encoded(_ term: String) -> String {
        term.addingPercentEncoding(withAllowedCharacters: plain) ?? term
    }
}
