import Foundation

// A group's name in one plain style, whoever made it. The rules write
// "Lisbon Flights" from words they lowercased to count; a model writes
// "Lisbon trip", or "Lisbon Trip", or shouts. All of them come out in
// sentence case, with names and acronyms as the pages themselves write
// them ("ThinkPad", "GPU"), and nothing dangling at the end ("Lisbon trip
// tabs"). Plain logic, so it's tested without a model.

extension Tidy {
    /// `name` in Field's style. `titles` are the group's pages' titles: how
    /// they write a word is the best evidence of how it's written.
    public static func polish(_ name: String, titles: [String] = []) -> String {
        var words = name.split(whereSeparator: \.isWhitespace).map(String.init)
        while words.count > 1, let last = words.last, filler.contains(last.lowercased()) { words.removeLast() }
        guard !words.isEmpty else { return "" }
        let written = forms(in: titles)
        let cased = words.enumerated().map { i, word in polish(word, first: i == 0, written: written) }
        return String(cased.joined(separator: " ").prefix(nameLimit))
    }

    private static func polish(_ word: String, first: Bool, written: [String: [String: Int]]) -> String {
        // A shape of its own (iPhone, r/thinkpad, C++, 6) is kept as it is.
        if isShaped(word) || !word.allSatisfy(\.isLetter) { return word }
        let lower = word.lowercased()
        // The pages' own shape for it, when most of them agree on one.
        let seen = written[lower] ?? [:]
        let total = seen.values.reduce(0, +)
        if let (form, count) = seen.filter({ isShaped($0.key) || isShout($0.key) }).max(by: { $0.value < $1.value }),
           count * 2 > total {
            return form
        }
        let everyday = Tidy.everyday.contains(lower) || stopWords.contains(lower) || seen[lower] != nil
        if isShout(word) {
            // An acronym nobody writes small stays; a shouted word doesn't.
            if !everyday, word.count <= 4 { return word }
            return first || !everyday ? capital(lower) : lower
        }
        if first { return capital(word) }
        return everyday ? lower : word
    }

    /// Every way the titles write each word, counted, by its lowercase.
    private static func forms(in titles: [String]) -> [String: [String: Int]] {
        var found: [String: [String: Int]] = [:]
        let edges = CharacterSet.punctuationCharacters.union(.symbols)
        for title in titles {
            for piece in title.split(whereSeparator: \.isWhitespace) {
                let word = piece.trimmingCharacters(in: edges)
                guard !word.isEmpty else { continue }
                found[word.lowercased(), default: [:]][word, default: 0] += 1
            }
        }
        return found
    }

    /// A capital after the first letter: ThinkPad, iPhone, GitHub. Not a
    /// word that's all capitals, which is a shout or an acronym.
    private static func isShaped(_ word: String) -> Bool {
        word.dropFirst().contains(where: \.isUppercase) && word.contains(where: \.isLowercase)
    }

    private static func isShout(_ word: String) -> Bool {
        word.count >= 2 && word.allSatisfy(\.isUppercase)
    }

    private static func capital(_ word: String) -> String {
        word.prefix(1).uppercased() + word.dropFirst()
    }

    /// Words that add nothing at the end of a name.
    static let filler: Set<String> = [
        "tabs", "tab", "pages", "page", "stuff", "things", "related", "group", "and", "&", "the", "of",
        "for", "to", "in", "on", "a", "an", "with", "etc",
    ]

    /// Words that are never names: what tabs are usually about, in the
    /// plural and the singular. After a group's first word they're written
    /// small; a word not here, and not written small by the pages, may be a
    /// name and is left as it came.
    static let everyday: Set<String> = [
        "trip", "trips", "travel", "flights", "flight", "hotels", "hotel", "holiday", "vacation", "planning", "plans",
        "shopping", "deals", "prices", "reviews", "review", "guide", "guides", "tips", "ideas", "notes",
        "recipe", "recipes", "cooking", "baking", "bread", "food", "dinner", "coffee",
        "news", "sport", "sports", "scores", "football", "weather", "politics", "finance", "money", "markets", "stocks",
        "work", "jobs", "school", "homework", "research", "reading", "articles", "papers", "docs", "documentation",
        "code", "coding", "programming", "tools", "design", "projects", "project", "testing", "tutorials", "tutorial",
        "music", "videos", "video", "films", "movies", "shows", "games", "gaming", "books", "podcasts", "photos",
        "laptops", "laptop", "phones", "phone", "cars", "bikes", "cameras", "keyboards", "headphones", "clothes",
        "health", "fitness", "running", "home", "garden", "house", "houses", "flats", "rentals",
        "mail", "email", "social", "forums", "search", "maps", "banking", "bills", "tax", "taxes",
        "benchmarks", "specs", "comparison", "comparisons", "upgrade", "setup", "repair", "learning", "courses",
    ]
}
