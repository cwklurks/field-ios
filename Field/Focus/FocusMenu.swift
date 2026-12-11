// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import UIKit

/// Focus's place in the browser: the address's long press, under the
/// page's own actions. Nothing new stands in the bar or the grid for it;
/// the menu is already where a page is acted on, under one thumb.
extension Browser {
    /// Focus…, or while a session runs its goal over how it's going and
    /// the way to end it. Nothing in Private, which Focus doesn't watch.
    func focusMenu() -> [UIMenuElement] {
        guard !privately else { return [] }
        guard let session = focus.session else {
            let start = UIAction(title: "Focus…", image: UIImage(systemName: "circle.circle")) { [weak self] _ in
                guard let self else { return }
                FocusSheets.showStart(self)
            }
            start.accessibilityIdentifier = "focus.menu.start"
            return [UIMenu(options: .displayInline, children: [start])]
        }
        let going = UIAction(title: "How It's Going", subtitle: focus.status, image: UIImage(systemName: "chart.bar")) { [weak self] _ in
            guard let self else { return }
            FocusSheets.showReport(self)
        }
        going.accessibilityIdentifier = "focus.menu.going"
        let end = UIAction(title: "End Focus", image: UIImage(systemName: "stop.circle")) { [weak self] _ in
            guard let self else { return }
            focus.end()
            FocusSheets.showReport(self)
        }
        end.accessibilityIdentifier = "focus.menu.end"
        return [UIMenu(title: session.goal, options: .displayInline, children: [going, end])]
    }

    /// Focus watches your everyday tabs and no others: Private's are never
    /// wired to it (see wirePrivate), so nothing of theirs is judged,
    /// counted or kept.
    func wireFocus() {
        focus.saved = saved
        focus.announce = { [toaster] in toaster.show($0) }
        focus.offer = { [toaster] in toaster.show($0, offering: $1) }
        focus.onScreen = { [weak self] in
            guard let self, !privately, !everyday.gridShown, !fieldOpen else { return nil }
            return everyday.current
        }
        focus.tab = { [weak self] id in self?.everyday.all.first { $0.id == id } }
        focus.leave = { [weak self] tab in self?.setAside(tab) ?? {} }
        focus.showSummary = { [weak self] in
            guard let self else { return }
            FocusSheets.showReport(self)
        }
        everyday.landed = { [focus] in focus.landed($0, $1) }
    }

    /// A page put off for later leaves the screen: back to where it was
    /// come from, or with nowhere to go back to its tab closes. Returns
    /// the way to bring it back, for the toast's Undo.
    private func setAside(_ tab: Tab) -> () -> Void {
        guard let url = tab.url else { return {} }
        if tab.canGoBack {
            tab.goBack()
            return { [weak tab] in tab?.load(url) }
        }
        let id = tab.id
        everyday.close(tab)
        return { [weak self] in
            guard let self, let position = everyday.closed.items.firstIndex(where: { $0.id == id }) else { return }
            everyday.reopen(at: position)
        }
    }
}
