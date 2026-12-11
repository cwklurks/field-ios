import FieldKit
import UIKit
import WebKit

/// Where each tab was when its picture was last taken: the words on screen.
/// A closed tab's card shows that picture, so reopening it has to land on
/// those words.
///
/// WebKit puts a page back where it was when it can. When the page comes
/// back shorter or in another order (a feed, a page still loading its
/// middle), or the tab closed before WebKit had noted the last scroll, it
/// can't, and Field finds the words itself (PageSpot.show).
///
/// In memory only, one per set of tabs: Private's are its own and go with it.
@MainActor final class SpotMarks {
    struct Mark: Equatable {
        var page: URL
        var words: TextDirective
    }

    /// How long a page gets to come back before Field stops watching it.
    static let patience = Duration.seconds(12)
    /// How long WebKit gets to put the page back itself, once it has loaded.
    static let grace = Duration.milliseconds(400)
    /// How long a page that loaded without the words gets to draw them.
    static let late = Duration.seconds(4)

    private var marks: [UUID: Mark] = [:]
    /// The last reopened tab's way back, while it's under way.
    private(set) var restoring: Task<Bool, Never>?

    func mark(for id: UUID) -> Mark? { marks[id] }

    /// Notes where `tab` is now. A page with no words on screen keeps no
    /// mark, and loses the one from before.
    func note(_ tab: Tab) async {
        guard let web = tab.web, tab.isPainted, tab.failure == nil, let url = tab.url else { return }
        let seen = await PageSpot.seen(in: web)
        guard tab.web === web else { return }
        marks[tab.id] = seen.map { Mark(page: Spot.page(of: url), words: $0) }
    }

    func forget(_ id: UUID) {
        marks[id] = nil
    }

    /// A reopened tab, once its page is back: if it isn't where it was,
    /// goes to the words that were on screen and marks them for a moment.
    /// `restoring` gives whether Field had to find them.
    func restore(_ tab: Tab) {
        let mark = marks[tab.id]
        restoring?.cancel()
        restoring = Task { [weak tab] in
            guard let mark, let tab, await Self.loaded(tab), let web = tab.web,
                  tab.url.map(Spot.page(of:)) == mark.page else { return false }
            let began = ContinuousClock.now
            while !Task.isCancelled, tab.web === web {
                // A finger on the page: where it goes is theirs now.
                if web.scrollView.isTracking || web.scrollView.isDecelerating { return false }
                let waited = ContinuousClock.now - began
                switch await PageSpot.shows(mark.words, in: web) {
                case true?: return false
                // WebKit may be putting it back itself, a moment after the load.
                case false? where waited >= Self.grace: return await PageSpot.show(mark.words, in: web)
                case nil where waited >= Self.late: return false
                default: try? await Task.sleep(for: .milliseconds(100))
                }
            }
            return false
        }
    }

    /// The tab's page has painted and stopped loading, within `patience`.
    private static func loaded(_ tab: Tab) async -> Bool {
        let limit = ContinuousClock.now + patience
        while ContinuousClock.now < limit, !Task.isCancelled {
            if tab.web != nil, tab.isPainted, !tab.isLoading { return tab.failure == nil }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}
