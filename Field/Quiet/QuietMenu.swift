// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import UIKit

extension Quiet {
    /// Quiet's item in the address menu's site group, beside the blocker's.
    /// Off everywhere, it turns Quiet on. On, it turns it off or back on
    /// for this site; turning it off everywhere is Settings' to do. A site
    /// turned off reloads, as the blocker's switch does, so what Quiet hid
    /// comes back; anything turned on takes hold on the page as it is.
    func menuItem(for tab: Tab, say: @escaping (String) -> Void) -> UIAction? {
        guard let url = tab.url, let site = SiteStore.site(of: url) else { return nil }
        let space = tab.space
        guard isOn else {
            return UIAction(title: "Turn On Quiet", subtitle: "No autoplay, cookie banners or asks",
                            image: UIImage(systemName: QuietMark.symbol)) { [weak self] _ in
                self?.setOn(true)
                say("Quiet is on.")
            }
        }
        let here = isOn(for: url, in: space)
        return UIAction(title: here ? "Turn Off Quiet on \(site)" : "Turn On Quiet on \(site)",
                        image: UIImage(systemName: here ? "bell" : QuietMark.symbol)) { [weak self, weak tab] _ in
            self?.set(!here, for: url, in: space)
            say(here ? "Quiet is off for \(site)." : "Quiet is on for \(site).")
            if here { tab?.reload() }
        }
    }
}
