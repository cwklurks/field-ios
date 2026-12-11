import Foundation

// Automatic Tidy's placement: the group a tab that has just settled
// clearly belongs to, if there is one. "Add similar tabs" asks the same
// thing and shows its answer in a sheet first; this moves the tab at once
// (with an Undo), so it asks for more. A group named for a site takes that
// site's pages. Any other group is about something, and the tab has to say
// so: by a word of the group's name that the group's own titles share, or
// by reading far more like the group than the fallback's clustering asks
// and clearly more like it than like the next. The rules alone, never a
// language model: it runs on every page, and the same tab must always land
// in the same place.

extension Tidy {
    /// A group as placement sees it: its name and the tabs in it.
    public struct Home: Sendable, Equatable {
        public let id: UUID
        public let name: String
        public let members: [TabInfo]

        public init(id: UUID, name: String, members: [TabInfo]) {
            self.id = id
            self.name = name
            self.members = members
        }
    }

    /// A tab joins a group when its average cosine distance to the group's
    /// tabs is below this. Half of `mergeBelow`, which a person checks in
    /// the preview sheet. On the phone's own vectors, over 24 tabs and four
    /// groups like real ones, the tabs that read like their group sat at
    /// 0.10 to 0.24, and the nearest that didn't belong at 0.27 (banana
    /// bread, to a sourdough group), 0.35 and 0.36 (FieldTests,
    /// AutoTidyVectorsTests). The gap is narrow, so the bar sits under it:
    /// a tab left loose costs nothing, and one moved wrongly costs trust.
    static let placeBelow = 0.25

    /// And it must be this much closer to that group than to any other.
    static let placeLead = 0.1

    /// The group `tab` clearly belongs to, or nil to leave it loose.
    public static func home(for tab: TabInfo, among groups: [Home],
                            embed: (String) -> [Double]?,
                            site: (String) -> String) -> UUID? {
        guard let place = place(of: tab.url, site: site) else { return nil }
        // Worked out once, and only if a group needs it.
        var own: [Double]?
        var asked = false
        var named: [UUID] = []
        var worded: [UUID] = []
        var near: [(id: UUID, distance: Double)] = []
        let words = Set(terms(in: tab.title).map(stem))
        for group in groups where !group.members.isEmpty {
            guard !group.members.contains(where: { $0.id == tab.id }) else { return nil }
            let here = group.members.filter { self.place(of: $0.url, site: site)?.key == place.key }.count
            if here >= 1, here * 2 >= group.members.count, key(group.name) == key(cap(place.name)) {
                named.append(group.id)
                continue
            }
            if shares(words, with: group) {
                worded.append(group.id)
                continue
            }
            if !asked {
                own = vector(for: tab, embed: embed)
                asked = true
            }
            guard let mine = own else { continue }
            let vectors = group.members.compactMap { vector(for: $0, embed: embed) }
            guard vectors.count >= 2 else { continue }
            let mean = vectors.reduce(0) { $0 + (1 - cosine(mine, $1)) } / Double(vectors.count)
            near.append((group.id, mean))
        }
        if !named.isEmpty { return named.count == 1 ? named[0] : nil }
        if !worded.isEmpty { return worded.count == 1 ? worded[0] : nil }
        near.sort { $0.distance < $1.distance }
        guard let best = near.first, best.distance < placeBelow else { return nil }
        if near.count > 1, near[1].distance - best.distance < placeLead { return nil }
        return best.id
    }

    /// A group's name says what it's about. A tab belongs when its title
    /// has a word of the name that at least half the group's titles, and
    /// two of them, have too: "ThinkPad" in "ThinkPad shopping". This is
    /// what places the names of products and places, which word vectors
    /// mostly don't know.
    private static func shares(_ words: Set<String>, with group: Home) -> Bool {
        let named = Set(terms(in: group.name).map(stem)).intersection(words)
        guard !named.isEmpty else { return false }
        let titles = group.members.map { Set(terms(in: $0.title).map(stem)) }
        return named.contains { word in
            let with = titles.filter { $0.contains(word) }.count
            return with >= 2 && with * 2 >= titles.count
        }
    }

    /// "ThinkPads" is "thinkpad": the plural's s, and nothing cleverer.
    static func stem(_ word: String) -> String {
        word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }
}
