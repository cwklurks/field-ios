// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import UIKit
import WebKit
import os

/// Reader: a page's article on its own, set for reading (ReaderView).
///
/// When a page finishes loading, Readability's quick check says whether it
/// reads as an article (`check`), and the tab says so (`Tab.readable`): the
/// bar shows a mark and the address's long press offers Reader. Reading the
/// article itself waits until it's wanted, and starts as that menu opens, so
/// it's usually done by the time Reader is chosen. The page underneath is
/// never touched: leaving Reader is the page where it was.
@MainActor enum Reader {
    static let log = Logger(subsystem: "com.connork.field", category: "reader")

    /// Each tab's article being read, for the page it was asked for.
    private static let reading = NSMapTable<Tab, Reading>.weakToStrongObjects()

    private final class Reading {
        let url: URL
        let task: Task<ReaderArticle?, Never>
        init(url: URL, task: Task<ReaderArticle?, Never>) {
            self.url = url
            self.task = task
        }
    }

    /// After a page has finished: whether it reads as an article, and if
    /// its site always opens in Reader, Reader.
    static func check(_ tab: Tab) {
        guard let web = tab.web, let url = web.url, ReaderOffer.worthChecking(url) else { return }
        Task {
            let found = try? await web.callAsyncJavaScript(ReaderScripts.check, contentWorld: Tab.world)
            // Gone on to another page meanwhile, or put to sleep.
            guard web === tab.web, web.url == url else { return }
            let readable = (found as? Bool) == true
            if tab.readable != readable { tab.readable = readable }
            guard readable, tab.visible, ReaderStore.shared.always(for: url, in: tab.space) else { return }
            open(tab, from: nil)
        }
    }

    /// The tab's article, cleaned and ready to show or keep: the sanitised
    /// HTML with its title, byline, site and date. Nil when the page has no
    /// article. Saved can call this to store what Reader shows.
    static func article(of tab: Tab) async -> ReaderArticle? {
        await prepare(tab)?.value
    }

    /// Starts reading the tab's article, or finds it already under way.
    @discardableResult
    static func prepare(_ tab: Tab) -> Task<ReaderArticle?, Never>? {
        guard let web = tab.web, let url = web.url else { return nil }
        if let found = reading.object(forKey: tab), found.url == url { return found.task }
        let task = Task<ReaderArticle?, Never> {
            let start = ContinuousClock.now
            let value = try? await web.callAsyncJavaScript(ReaderScripts.extract, contentWorld: Tab.world)
            let article = ReaderArticle(url: url, script: value ?? nil)
            log.notice("read the article in \((ContinuousClock.now - start).formatted(.units(allowed: [.milliseconds])), privacy: .public)")
            return article
        }
        reading.setObject(Reading(url: url, task: task), forKey: tab)
        return task
    }

    /// Reader over the tab, from `presenter` or whatever is on top.
    static func open(_ tab: Tab, from presenter: UIViewController?, saved: SavedStore? = nil) {
        guard let url = tab.web?.url, let task = prepare(tab) else { return }
        guard let presenter = presenter ?? top(), presenter.presentedViewController == nil else { return }
        let view = ReaderView(tab: tab, url: url, article: task, saved: saved)
        presenter.present(view, animated: true)
    }

    /// "Show Reader", for the address's long press, when the page reads as an
    /// article. Opening the menu starts reading it.
    static func menuItem(for tab: Tab, presenter: UIViewController, saved: SavedStore? = nil) -> UIMenuElement? {
        guard tab.readable else { return nil }
        prepare(tab)
        return UIAction(title: "Show Reader", image: UIImage(systemName: "text.page")) { [weak tab, weak presenter] _ in
            guard let tab else { return }
            open(tab, from: presenter, saved: saved)
        }
    }

    /// The controller everything else is under, when nothing covers it.
    private static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let root = scenes.flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
        return root?.presentedViewController == nil ? root : nil
    }
}
