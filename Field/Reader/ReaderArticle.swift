// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import Foundation

/// An article as Reader shows it: its words, already cleaned of anything
/// that could run or fetch other than its pictures (ReaderScripts.clean),
/// and what's known about it. Saved can keep one as it is and show it again
/// with ReaderPage.html(for:style:), which needs nothing but the pictures.
struct ReaderArticle: Equatable, Sendable {
    /// The page it was read from.
    let url: URL
    let title: String
    /// Who wrote it, without a leading "By"; nil when unknown.
    let byline: String?
    /// The site's own name, or its host.
    let site: String?
    let published: Date?
    let excerpt: String?
    /// The page's language and direction, for hyphenation and right-to-left text.
    let lang: String?
    let dir: String?
    /// The cleaned article, as HTML to go inside ReaderPage's document.
    let html: String
    /// Its text alone.
    let text: String

    var minutes: Int { ReadingTime.minutes(for: text) }

    /// "Jane Doe · 4 Mar 2026 · 6 min read".
    var meta: String { ReaderLine.meta(byline: byline, date: published, minutes: minutes) }

    /// From what ReaderScripts.extract returns; nil for anything else.
    init?(url: URL, script value: Any?) {
        guard let found = value as? [String: Any], let html = found["html"] as? String, !html.isEmpty else { return nil }
        let string = { (key: String) -> String? in
            (found[key] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        }
        self.url = url
        // The site's name, from the page's metadata or else from its title.
        let named = string("siteName")
        let split = ReaderLine.split(ReaderLine.title(string("title") ?? "", site: named), heading: string("heading"))
        site = ReaderLine.site(name: named ?? split.site, host: url.host())
        title = split.title.isEmpty ? site ?? url.absoluteString : split.title
        byline = ReaderLine.byline(string("byline"))
        published = ReaderLine.date(string("publishedTime"))
        excerpt = string("excerpt")
        lang = string("lang")
        dir = string("dir").flatMap { ["ltr", "rtl", "auto"].contains($0.lowercased()) ? $0.lowercased() : nil }
        self.html = html
        text = string("text") ?? ""
    }
}
