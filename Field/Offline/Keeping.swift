// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import Foundation
import WebKit

/// Making a saved page's copy from the tab that's showing it: a PDF's file
/// as the reader has it, or the page as WebKit archives it, pictures and
/// styles included. Nothing is fetched for it: it's what the tab already has.
extension Offline {
    /// The copy, once it's on the phone. Nil when the tab isn't showing that
    /// page, the page never loaded, or there's nowhere to put it.
    @discardableResult
    func keep(_ tab: Tab, for page: SavedPage) async -> OfflineCopy? {
        guard tab.failure == nil, let url = tab.url, Saved.same(url, page.url), !keeping.contains(page.id) else { return nil }
        began(page.id)
        defer { ended(page.id) }
        if tab.pdf.reader != nil {
            guard let file = await tab.pdf.ready() else { return nil }
            return await keep(copyOf: file, as: .pdf, for: page.id)
        }
        guard let web = tab.web else { return nil }
        // A page still arriving is given a moment to finish.
        let limit = ContinuousClock.now + .seconds(8)
        while web.isLoading, ContinuousClock.now < limit {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard tab.web === web, tab.failure == nil, let now = tab.url, Saved.same(now, page.url), tab.pdf.reader == nil else { return nil }
        let data: Data? = await withCheckedContinuation { done in
            web.createWebArchiveData { done.resume(returning: try? $0.get()) }
        }
        guard let data else { return nil }
        return await keep(data, as: .page, for: page.id)
    }

    /// A saved page finished loading in an everyday tab: if it has no copy
    /// yet, it gets one now. A page being read from its copy has one
    /// already. Never from a private tab: what's read there stays there.
    func keepIfSaved(_ tab: Tab) {
        guard tab.space == nil, let url = tab.url, let page = saved?.page(for: url),
              !shelf.has(page.id), !declined.contains(page.id) else { return }
        Task {
            let copy = await keep(tab, for: page)
            // Asked for from Saved: said, where the rest are kept quietly.
            if wants(page.id), copy != nil { tab.announce(Offline.said) }
        }
    }

    static let said = "Kept for reading offline."
}
