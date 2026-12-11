// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import Foundation
import UIKit
import WebKit

/// Each site's zoom and desktop setting (FieldKit's SiteChoices), by its
/// registrable domain. Everyday's are kept in UserDefaults "site.settings",
/// as the shields are; a private session's live only in memory, and go when
/// the session does.
@MainActor final class SiteStore {
    static let shared = SiteStore()
    static let key = "site.settings"

    private let defaults: UserDefaults
    private var choices: SiteChoices
    /// The private session the private settings are for: once it's wiped,
    /// the next one starts again from everyday's.
    private weak var session: Tabs?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let kept = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SiteSettings.self, from: $0) }
        choices = SiteChoices(kept: kept ?? SiteSettings())
    }

    /// The site a page's settings are kept by, the shield's; nil for a page
    /// with no host.
    static func site(of url: URL?) -> String? {
        guard let host = url?.host(), !host.isEmpty else { return nil }
        return ContentBlocking.shared.site(host)
    }

    func zoom(for url: URL?, in space: PrivateSpace?) -> Double {
        guard let site = Self.site(of: url) else { return 1 }
        return read(space).zoom(for: site, privately: space != nil)
    }

    func isDesktop(_ url: URL?, in space: PrivateSpace?) -> Bool {
        guard let site = Self.site(of: url) else { return false }
        return read(space).isDesktop(site, privately: space != nil)
    }

    /// What a page's navigation asks WebKit for.
    func mode(for url: URL?, in space: PrivateSpace?) -> WKWebpagePreferences.ContentMode {
        isDesktop(url, in: space) ? .desktop : .recommended
    }

    /// WebKit's desktop agent keeps the app name the tab gives it, with
    /// "Mobile" in it, and sites take that for a phone. So the desktop
    /// version says what Safari on a Mac says; nil leaves WebKit's own.
    static func agent(for mode: WKWebpagePreferences.ContentMode) -> String? {
        guard mode == .desktop else { return nil }
        let version = UIDevice.current.systemVersion.split(separator: ".").prefix(2).joined(separator: ".")
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(version) Safari/605.1.15"
    }

    func zoomIn(_ url: URL?, in space: PrivateSpace?) { change(url, space) { $0.zoomIn($1, privately: $2) } }
    func zoomOut(_ url: URL?, in space: PrivateSpace?) { change(url, space) { $0.zoomOut($1, privately: $2) } }
    func resetZoom(_ url: URL?, in space: PrivateSpace?) { change(url, space) { $0.resetZoom($1, privately: $2) } }

    func setDesktop(_ on: Bool, for url: URL?, in space: PrivateSpace?) {
        change(url, space) { $0.setDesktop(on, for: $1, privately: $2) }
    }

    /// The choices, with a finished private session's forgotten.
    private func read(_ space: PrivateSpace?) -> SiteChoices {
        if let space, space.tabs !== session {
            choices.endPrivate()
            session = space.tabs
        }
        return choices
    }

    private func change(_ url: URL?, _ space: PrivateSpace?, _ apply: (inout SiteChoices, String, Bool) -> Void) {
        guard let site = Self.site(of: url) else { return }
        _ = read(space)
        apply(&choices, site, space != nil)
        guard space == nil, let data = try? JSONEncoder().encode(choices.kept) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
