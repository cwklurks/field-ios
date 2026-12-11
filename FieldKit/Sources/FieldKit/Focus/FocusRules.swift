// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

// Focus: while a session runs, each page opened in an everyday tab is
// judged on topic or off against the goal typed at its start. These are the
// cheap rules that go first, from the page's address and title alone: a
// search, a site the goal names, a page saying the goal's words and
// reference sites are on topic; an obvious feed is off. What they can't say
// is left to a model, with the answer that stands when there's none. A
// plain function of its inputs: nothing here reads a page or asks a model.

public enum FocusRules {
    public enum Verdict: String, Codable, Sendable {
        case on, off
    }

    public enum Call: Sendable, Equatable {
        case on
        case off
        /// The rules can't say. A model's to judge; `lean` stands when
        /// there's none, or it mustn't be asked (Low Power Mode).
        case unsure(lean: Verdict)
    }

    public struct Page: Sendable, Equatable {
        public let url: URL
        public let title: String

        public init(url: URL, title: String) {
            self.url = url
            self.title = title
        }
    }

    /// `engine` is the search template chosen in Settings; `known` is the
    /// sites that had an on-topic page this session; `feeds` adds to the
    /// feed sites (the tests' own); `site` gives a host's registrable domain.
    public static func judge(_ page: Page, goal: String, engine: String, known: Set<String> = [],
                             feeds: Set<String> = [], site: (String) -> String) -> Call {
        guard let host = page.url.host()?.lowercased(), !host.isEmpty else { return .on }
        if isSearch(page.url, engine: engine) { return .on }
        let place = site(host)
        if names(goal, place) { return .on }
        let said = says(page, words(of: goal))
        if isFeed(place, also: feeds) {
            if isFeedPage(page.url) { return .off }
            return .unsure(lean: said ? .on : .off)
        }
        if said || isReference(host, site: place) || known.contains(place) { return .on }
        return .unsure(lean: .on)
    }

    // MARK: - the goal's words

    /// The words that say what the goal is about, as they're compared:
    /// lower case, no accents, singular. What's being done ("finish",
    /// "report") and when ("tonight") say nothing about the subject.
    static func words(of goal: String) -> [String] {
        var seen = Set<String>()
        return tokens(goal).filter { !stop.contains($0) && seen.insert($0).inserted }
    }

    private static func tokens(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }
            .filter { $0.count >= 3 }
            .map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : String($0) }
    }

    /// The title or the address says one of the goal's words, or starts
    /// one: "chem" is "chemistry".
    private static func says(_ page: Page, _ words: [String]) -> Bool {
        guard !words.isEmpty else { return false }
        let heard = tokens(page.title) + tokens(page.url.host() ?? "") + tokens(page.url.path())
        return words.contains { word in
            heard.contains { $0 == word || (word.count >= 4 && $0.hasPrefix(word)) || ($0.count >= 4 && word.hasPrefix($0)) }
        }
    }

    /// The goal says the site's own name: "answer my reddit messages".
    private static func names(_ goal: String, _ site: String) -> Bool {
        let name = site.split(separator: ".").first.map(String.init) ?? site
        let called = [name] + (aliases[site] ?? [])
        let said = Set(tokens(goal))
        return called.contains { $0.count >= 3 && said.contains($0) }
    }

    private static let aliases = ["x.com": ["twitter"], "youtu.be": ["youtube"], "twitter.com": ["tweet"]]

    private static let stop: Set<String> = [
        "the", "and", "but", "for", "with", "from", "into", "about", "over", "after", "before", "our", "your", "their",
        "his", "her", "its", "thi", "that", "these", "those", "are", "was", "were", "have", "has", "had", "need",
        "want", "will", "can", "should", "must", "some", "any", "all", "more", "most", "due", "get", "got", "make",
        "made", "making", "done", "doing", "doe", "did", "out", "off", "not", "then", "than", "just", "also",
        // What's being done.
        "finish", "finishing", "complete", "write", "writing", "read", "reading", "study", "studying", "learn",
        "learning", "review", "reviewing", "revise", "revising", "prepare", "prep", "plan", "planning", "research",
        "researching", "work", "working", "start", "starting", "begin", "continue", "draft", "edit", "editing",
        "submit", "send", "check", "fix", "build", "find", "look", "answer", "reply", "practice", "practise",
        // What it's done to.
        "report", "essay", "paper", "homework", "assignment", "project", "note", "outline", "presentation", "slide",
        "quiz", "test", "exam", "midterm", "final", "clas", "class", "course", "lecture", "chapter", "page",
        "problem", "set", "worksheet", "task", "stuff", "thing", "email", "message", "question",
        // When.
        "today", "tonight", "tomorrow", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "week", "weekend", "morning", "afternoon", "evening", "night", "now", "later",
    ]

    // MARK: - searches

    /// The results page of the engine chosen, or of any Field offers.
    private static func isSearch(_ url: URL, engine: String) -> Bool {
        if Engine.isResults(url, template: engine) { return true }
        return Engine.allCases.contains { $0 != .custom && Engine.isResults(url, template: $0.template(custom: "")) }
    }

    // MARK: - feeds

    /// Sites that are mostly a feed: social, video, things that scroll.
    public static func isFeed(_ site: String, also extra: Set<String> = []) -> Bool {
        feedSites.contains(site) || extra.contains(site)
    }

    private static let feedSites: Set<String> = [
        "youtube.com", "youtu.be", "tiktok.com", "instagram.com", "facebook.com", "x.com", "twitter.com",
        "reddit.com", "twitch.tv", "netflix.com", "snapchat.com", "pinterest.com", "tumblr.com", "threads.net",
        "threads.com", "bsky.app", "9gag.com", "imgur.com", "hulu.com", "disneyplus.com", "primevideo.com",
        "max.com", "crunchyroll.com", "kick.com", "dailymotion.com", "discord.com", "buzzfeed.com",
    ]

    /// The feed itself rather than one thing on it: the front page, or a
    /// path that only ever scrolls.
    private static func isFeedPage(_ url: URL) -> Bool {
        let parts = url.path().lowercased().split(separator: "/")
        guard let first = parts.first else { return true }
        if feedPaths.contains(String(first)) { return true }
        // Reddit's own front pages.
        return first == "r" && parts.count >= 2 && ["all", "popular"].contains(parts[1])
    }

    private static let feedPaths: Set<String> = [
        "home", "feed", "foryou", "fyp", "explore", "shorts", "reels", "reel", "browse", "trending", "popular",
        "discover", "following", "notifications", "best", "hot", "new", "top",
    ]

    // MARK: - reference

    /// Reference, docs and the places work is written: on topic without
    /// asking, since a wrong "on" costs nothing and a model call does.
    private static func isReference(_ host: String, site: String) -> Bool {
        if referenceSites.contains(site) { return true }
        if let first = host.split(separator: ".").first, referenceHosts.contains(String(first)) { return true }
        return host.hasSuffix(".edu") || host.hasSuffix(".gov") || host.contains(".ac.") || host.contains(".edu.")
    }

    private static let referenceSites: Set<String> = [
        "wikipedia.org", "wiktionary.org", "wikibooks.org", "wikiversity.org", "wikimedia.org", "stackoverflow.com",
        "stackexchange.com", "khanacademy.org", "libretexts.org", "openstax.org", "britannica.com",
        "wolframalpha.com", "arxiv.org", "jstor.org", "doi.org", "sciencedirect.com", "springer.com", "nature.com",
        "overleaf.com", "notion.so", "quizlet.com", "desmos.com", "geogebra.org", "instructure.com", "coursera.org",
        "edx.org", "readthedocs.io", "merriam-webster.com", "dictionary.com", "thesaurus.com",
    ]

    private static let referenceHosts: Set<String> = [
        "docs", "doc", "developer", "developers", "learn", "support", "help", "api", "wiki", "scholar", "translate",
        "classroom", "drive",
    ]

    // MARK: - the model's question

    public static let instructions = """
        You help a person stay on one task while they browse the web. \
        You're given their goal, then one web page: its site, its title and the start of its text. \
        Say whether the page is on topic for the goal. \
        Research, references, tools and anything that could plausibly be part of the work are on topic. \
        Entertainment, social feeds, shopping and news that have nothing to do with the goal are off topic. \
        When it could be either, say it's on topic.
        """

    /// One page, as the model is asked about it: the site without its
    /// address's path or query, the title, and a short piece of its text
    /// with the space squeezed out.
    public static func question(goal: String, page: Page, excerpt: String) -> String {
        var host = page.url.host()?.lowercased() ?? ""
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let text = excerpt.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var lines = ["Goal: \(goal)", "Site: \(host)", "Title: \(page.title.prefix(120))"]
        if !text.isEmpty { lines.append("Page text: \(text.prefix(excerptLimit))") }
        return lines.joined(separator: "\n")
    }

    /// How much of a page's text the model reads.
    public static let excerptLimit = 500
}
