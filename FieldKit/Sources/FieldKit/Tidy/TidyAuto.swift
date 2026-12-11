import Foundation

// Automatic Tidy's own rules, apart from the grouping itself: which of the
// groups found among loose tabs is worth offering, and which tabs it must
// never touch. A tab a person grouped, ungrouped or moved is theirs from
// then on, and so is one in an offer they turned down. Plain logic; the
// app keeps the ids and does the offering.

extension Tidy {
    public enum Auto {
        /// Tabs enough to offer a group for. Two alike is a coincidence;
        /// the Tidy button, which is asked for, still shows pairs.
        public static let minimum = 3

        /// The one group to offer, if any is big enough: one with a tab
        /// from `fresh` (just opened) before any other, then the biggest,
        /// then the first.
        public static func pick(_ groups: [TidyGroup], fresh: Set<UUID>) -> TidyGroup? {
            let enough = groups.filter { $0.ids.count >= minimum }
            let recent = enough.filter { group in group.ids.contains { fresh.contains($0) } }
            var best: TidyGroup?
            for group in recent.isEmpty ? enough : recent where group.ids.count > (best?.ids.count ?? 0) {
                best = group
            }
            return best
        }

        /// The tabs automatic Tidy leaves alone, by id and nothing else.
        public struct Hands: Equatable, Sendable {
            public private(set) var off: Set<UUID>

            public init() { off = [] }

            /// From `stored`; anything that isn't an id is passed over.
            public init(stored: [String]) {
                off = Set(stored.compactMap(UUID.init(uuidString:)))
            }

            /// What's kept between launches, in a steady order.
            public var stored: [String] { off.map(\.uuidString).sorted() }

            public func allows(_ tab: UUID) -> Bool { !off.contains(tab) }

            /// A person changed the grouping (Apply, Undo, Ungroup): every
            /// tab that's somewhere else now is theirs.
            public mutating func moved(from before: Session.Grouping, to after: Session.Grouping) {
                for tab in Set(before.membership.keys).union(after.membership.keys)
                where before.membership[tab] != after.membership[tab] {
                    off.insert(tab)
                }
            }

            /// An offer turned down, or tabs unchecked in its preview.
            public mutating func declined(_ tabs: [UUID]) {
                off.formUnion(tabs)
            }

            /// Closed tabs are forgotten.
            public mutating func keep(only open: Set<UUID>) {
                off.formIntersection(open)
            }
        }
    }
}
