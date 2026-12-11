import Foundation

// What the fallback's word vectors can't see: a name. Three tabs about
// Lisbon on three sites share no site and, to vectors that have never met
// "Lisbon", no meaning, but their titles all say it. Automatic Tidy offers
// these too: loose tabs on more than one site whose titles share a word
// that isn't an everyday one or a site's own name. Only ever an offer,
// which a person sees before anything moves.

extension Tidy.Auto {
    /// Groups of `minimum` or more of `tabs`, each named for the word its
    /// titles share. The word most tabs share first; a tab is in one group.
    public static func threads(_ tabs: [TabInfo], site: (String) -> String) -> [TidyGroup] {
        let places = tabs.map { Tidy.place(of: $0.url, site: site)?.key }
        // A site's name in a title is where the page is, not what it's about.
        let sites = Set(tabs.compactMap { Tidy.host(of: $0.url) }.flatMap { $0.split(separator: ".").map(String.init) })
        let words = tabs.map { tab in
            Set(Tidy.terms(in: tab.title).filter { word in
                word.count >= 4 && word.first?.isLetter == true && !sites.contains(word)
                    && !Tidy.everyday.contains(word) && !common.contains(word)
            }.map(Tidy.stem))
        }
        var holders: [String: [Int]] = [:]
        for (i, set) in words.enumerated() {
            for word in set { holders[word, default: []].append(i) }
        }
        let ranked = holders.filter { $0.value.count >= minimum }
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
        var taken: Set<Int> = []
        var found: [TidyGroup] = []
        for (word, all) in ranked {
            let members = all.filter { !taken.contains($0) }
            guard members.count >= minimum, Set(members.compactMap { places[$0] }).count >= 2 else { continue }
            taken.formUnion(members)
            let titles = members.map { tabs[$0].title }
            found.append(TidyGroup(name: Tidy.polish(word, titles: titles), ids: members.map { tabs[$0].id }))
        }
        return found
    }

    /// Words in a great many titles that say nothing of what a page is about.
    static let common: Set<String> = [
        "best", "official", "online", "free", "latest", "update", "updates", "login", "sign", "account", "welcome",
        "part", "edition", "world", "today", "live", "watch", "shop", "store", "sale", "price", "list", "year",
        "years", "week", "time", "times", "people", "ways", "need", "know", "make", "using", "versus", "complete",
        "ultimate", "beginner", "beginners", "easy", "simple", "great", "good", "full", "first", "page", "site",
        "website", "blog", "post", "posts", "thread", "question", "questions", "answers", "help", "support",
        "about", "contact", "dashboard", "settings", "results", "report", "story", "stories", "what", "which",
    ]
}
