import Foundation

// A spot on a page: the words that were on screen, as a link that brings
// any browser back to them. Field's script reads the page's text off it,
// block by block, and says which words were on screen; this chooses what
// the link says.
//
// A browser takes the first match on the page, and a term can't run from
// one block (a paragraph, a heading, a list item) into the next. So the
// link names the first few words on screen and the last few, grows either
// until its first match is the one meant, and only then adds the words
// just outside as a prefix or suffix.

public enum Spot {
    /// A word on the page: which block, and which word of it.
    public struct Place: Equatable, Sendable {
        public var block: Int
        public var word: Int

        public init(block: Int, word: Int) {
            self.block = block
            self.word = word
        }
    }

    /// The page's text and the part of it on screen.
    public struct Reading: Equatable, Sendable {
        /// Each block's text, top to bottom, its words a space apart.
        public var blocks: [String]
        /// The first word on screen and the last, both counted.
        public var first: Place
        public var last: Place

        public init(blocks: [String], first: Place, last: Place) {
            self.blocks = blocks
            self.first = first
            self.last = last
        }
    }

    /// Words a term starts with, and the most it grows to.
    static let few = 4
    static let most = 8
    /// A passage this short is named whole, with no end.
    static let short = 10
    /// The most words taken from outside as a prefix or suffix.
    static let context = 4

    static let delimiter = ":~:"

    /// The page's address without any directive it was opened with.
    public static func page(of url: URL) -> URL {
        let text = url.absoluteString
        guard let hash = text.firstIndex(of: "#"),
              let cut = text.range(of: delimiter, range: hash..<text.endIndex) else { return url }
        let plain = text[..<cut.lowerBound]
        return URL(string: String(plain.hasSuffix("#") ? plain.dropLast() : plain)) ?? url
    }

    /// The directive for what's on screen, or nil when no words are. When
    /// the page repeats itself past what a prefix can tell apart, the link
    /// is still made, and lands on the earlier copy.
    public static func directive(for reading: Reading) -> TextDirective? {
        let page = Page(reading.blocks)
        let (first, last) = (reading.first, reading.last)
        guard page.has(first), page.has(last), (first.block, first.word) <= (last.block, last.word) else { return nil }

        let together = first.block == last.block
        let reach = together ? last.word : page.words[first.block].count - 1
        let room = reach - first.word + 1
        let whole = together && room <= short

        // The start: longer first, then with the words before it.
        let lengths = whole ? [room] : Array(min(few, room)...min(most, room))
        let before = page.before(first)
        var tries = lengths.map { (length: $0, prefix: 0) }
        if !before.isEmpty { tries += (1...min(context, before.count)).map { (length: lengths[0], prefix: $0) } }
        var start = (words: first.word..<first.word + lengths[0], prefix: [String]())
        for attempt in tries {
            start = (first.word..<first.word + attempt.length, Array(before.suffix(attempt.prefix)))
            let term = page.term(first.block, start.words)
            if !page.matches(term, from: (0, 0), before: (first.block, page.offset(first)),
                             after: fold(start.prefix), then: nil) { break }
        }
        let prefix = start.prefix.isEmpty ? nil : start.prefix.joined(separator: " ")
        let opening = page.words[first.block][start.words].joined(separator: " ")
        guard !whole else { return TextDirective(prefix: prefix, start: opening) }

        // The end: the first match after the start has to be this one.
        let floor = together ? start.words.upperBound : 0
        let space = last.word - floor + 1
        let sizes = Array(min(few, space)...min(most, space))
        let after = page.after(last)
        var ends = sizes.map { (length: $0, suffix: 0) }
        if !after.isEmpty { ends += (1...min(context, after.count)).map { (length: sizes[0], suffix: $0) } }
        let from = (first.block, page.offset(first) + page.term(first.block, start.words).count)
        var end = (words: last.word + 1 - sizes[0]..<last.word + 1, suffix: [String]())
        for attempt in ends {
            end = (last.word + 1 - attempt.length..<last.word + 1, Array(after.prefix(attempt.suffix)))
            let term = page.term(last.block, end.words)
            let place = Place(block: last.block, word: end.words.lowerBound)
            if !page.matches(term, from: from, before: (last.block, page.offset(place)),
                             after: nil, then: fold(end.suffix)) { break }
        }
        return TextDirective(
            prefix: prefix, start: opening,
            end: page.words[last.block][end.words].joined(separator: " "),
            suffix: end.suffix.isEmpty ? nil : end.suffix.joined(separator: " "))
    }

    /// Words as a browser compares them: case and accents aside.
    private static func fold(_ words: [String]) -> String? {
        words.isEmpty ? nil : words.map(fold).joined(separator: " ")
    }

    private static func fold(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The page's blocks as words, and folded for comparing.
    private struct Page {
        let words: [[String]]
        private let folded: [[String]]
        private let text: [String]

        init(_ blocks: [String]) {
            words = blocks.map { $0.split(separator: " ").map(String.init) }
            folded = words.map { $0.map(Spot.fold) }
            text = folded.map { $0.joined(separator: " ") }
        }

        func has(_ place: Place) -> Bool {
            words.indices.contains(place.block) && words[place.block].indices.contains(place.word)
        }

        /// How far into its block's folded text a word starts.
        func offset(_ place: Place) -> Int {
            folded[place.block][..<place.word].reduce(0) { $0 + $1.count + 1 }
        }

        func term(_ block: Int, _ range: Range<Int>) -> String {
            folded[block][range].joined(separator: " ")
        }

        /// The words leading up to a place: its own block's, or when it
        /// opens its block, the end of the last block with any.
        func before(_ place: Place) -> [String] {
            if place.word > 0 { return Array(words[place.block][..<place.word].suffix(Spot.context)) }
            let block = words[..<place.block].last { !$0.isEmpty } ?? []
            return Array(block.suffix(Spot.context))
        }

        /// The words that follow a place, the same way.
        func after(_ place: Place) -> [String] {
            let rest = words[place.block][(place.word + 1)...]
            if !rest.isEmpty { return Array(rest.prefix(Spot.context)) }
            let block = words[(place.block + 1)...].first { !$0.isEmpty } ?? []
            return Array(block.prefix(Spot.context))
        }

        /// Whether `term` turns up from one place up to another, where
        /// the one meant starts. Stricter than a browser, which wants
        /// whole words: a match inside a longer word counts here, and only
        /// costs a longer link. `after` and `then` are a prefix and a
        /// suffix a match must have.
        func matches(_ term: String, from: (block: Int, offset: Int), before: (block: Int, offset: Int),
                     after prefix: String?, then suffix: String?) -> Bool {
            for block in from.block...before.block {
                let text = text[block]
                var search = text.startIndex..<text.endIndex
                while let found = text.range(of: term, range: search) {
                    search = text.index(after: found.lowerBound)..<text.endIndex
                    let offset = text.distance(from: text.startIndex, to: found.lowerBound)
                    if block == from.block, offset < from.offset { continue }
                    if block == before.block, offset >= before.offset { break }
                    if let prefix, !leading(block, text[..<found.lowerBound]).hasSuffix(prefix) { continue }
                    if let suffix, !trailing(block, text[found.upperBound...]).hasPrefix(suffix) { continue }
                    return true
                }
            }
            return false
        }

        private func leading(_ block: Int, _ head: Substring) -> String {
            let head = head.trimmingCharacters(in: .whitespaces)
            return head.isEmpty ? text[..<block].last { !$0.isEmpty } ?? "" : head
        }

        private func trailing(_ block: Int, _ tail: Substring) -> String {
            let tail = tail.trimmingCharacters(in: .whitespaces)
            return tail.isEmpty ? text[(block + 1)...].first { !$0.isEmpty } ?? "" : tail
        }
    }
}
