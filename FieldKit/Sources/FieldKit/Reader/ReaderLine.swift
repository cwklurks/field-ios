// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// What Reader says around an article's title: the site's name above it, and
/// under it who wrote it, when, and how long it takes.
public enum ReaderLine {
    /// The author as Readability found them, without a leading "By", or nil
    /// when what it found is too long to be a name.
    public static func byline(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        if let by = text.range(of: #"^by\s+"#, options: [.regularExpression, .caseInsensitive]) {
            text = String(text[by.upperBound...])
        }
        // Pages run the name into the date or the reading time: "Ada Marlow · 14 minute read".
        if let cut = text.range(of: #"\s+[·|•–—]\s+"#, options: .regularExpression) {
            text = String(text[..<cut.lowerBound])
        }
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty, text.count <= 100 else { return nil }
        return text
    }

    /// A page's published time, from its metadata: ISO 8601 with or without
    /// fractions of a second, or a bare day.
    public static func date(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let date = try? Date(raw, strategy: .iso8601) { return date }
        if let date = try? Date(raw, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) { return date }
        if let date = try? Date(raw, strategy: Date.ISO8601FormatStyle().year().month().day()) { return date }
        return nil
    }

    /// "Jane Doe · 4 Mar 2026 · 6 min read", with whatever is known.
    public static func meta(byline: String?, date: Date?, minutes: Int, locale: Locale = .current, zone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
        style.timeZone = zone
        return [byline, date.map { $0.formatted(style) }, ReadingTime.label(minutes: minutes)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// The title without the site's name at either end ("Story | Site"),
    /// since Reader says the site above it. Left whole when that's all it is.
    public static func title(_ raw: String, site: String?) -> String {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let site = site?.trimmingCharacters(in: .whitespaces), !site.isEmpty else { return title }
        let separators = [" | ", " - ", " – ", " — ", " · ", " :: ", " / "]
        for separator in separators {
            if title.lowercased().hasSuffix((separator + site).lowercased()) {
                let rest = String(title.dropLast(separator.count + site.count)).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { return rest }
            }
            if title.lowercased().hasPrefix((site + separator).lowercased()) {
                let rest = String(title.dropFirst(separator.count + site.count)).trimmingCharacters(in: .whitespaces)
                if !rest.isEmpty { return rest }
            }
        }
        return title
    }

    public struct Split: Equatable, Sendable {
        public let title: String
        public let site: String?

        public init(title: String, site: String?) {
            self.title = title
            self.site = site
        }
    }

    /// The title, when it's the page's heading with the site's name before
    /// or after it, cut to the heading, with what was left as the site.
    public static func split(_ raw: String, heading: String?) -> Split {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let heading = heading?.split(whereSeparator: \.isWhitespace).joined(separator: " "), heading.count >= 4,
              title.count > heading.count else { return Split(title: title, site: nil) }
        let marks = CharacterSet(charactersIn: "|-–—·:/•»").union(.whitespaces)
        let rest: Substring
        if title.hasPrefix(heading) {
            rest = title.dropFirst(heading.count)
        } else if title.hasSuffix(heading) {
            rest = title.dropLast(heading.count)
        } else {
            return Split(title: title, site: nil)
        }
        // Only a separator between them: "Story, continued" isn't a site.
        guard let first = rest.unicodeScalars.first, marks.contains(first) || rest.unicodeScalars.last.map(marks.contains) == true
        else { return Split(title: title, site: nil) }
        let site = rest.trimmingCharacters(in: marks)
        guard rest.unicodeScalars.contains(where: { marks.contains($0) && !CharacterSet.whitespaces.contains($0) }) else {
            return Split(title: title, site: nil)
        }
        return Split(title: heading, site: site.isEmpty ? nil : site)
    }

    /// The site's own name, or its host without the www.
    public static func site(name: String?, host: String?) -> String? {
        if let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return name }
        guard let host, !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
