// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import Foundation
import WebKit

/// Quiet: pages don't interrupt you. While it's on, nothing plays by itself,
/// cookie banners are hidden, asks for the camera and microphone are turned
/// down, and a page's alerts, confirms and prompts, and the "Popup blocked"
/// toast, are held back. One switch for every tab, Private's too, with the
/// sites you turn it off for (FieldKit's QuietChoices). Everyday's are kept
/// in UserDefaults "quiet"; Private's sites live only in memory.
@MainActor @Observable final class Quiet {
    static let shared = Quiet()
    static let key = "quiet"

    @ObservationIgnored private let defaults: UserDefaults
    private var choices: QuietChoices
    /// The private session Private's sites are for, as SiteStore keeps it.
    @ObservationIgnored private weak var session: Tabs?
    /// Tabs with a web view, told when Quiet changes so their pages follow.
    @ObservationIgnored private let tabs = NSHashTable<Tab>.weakObjects()

    /// Saving battery (Power), which holds autoplay with Quiet off too.
    @ObservationIgnored private let saving: () -> Bool

    init(defaults: UserDefaults = .standard, saving: @escaping () -> Bool = { Power.saving }) {
        self.defaults = defaults
        self.saving = saving
        let kept = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(QuietSettings.self, from: $0) }
        choices = QuietChoices(kept: kept ?? QuietSettings())
    }

    /// Whether autoplay is held for a page, or for new web views with no
    /// page yet. The one place to ask: anything else that should hold it
    /// (Low Power Mode) belongs in here.
    func holdsAutoplay(for url: URL? = nil, in space: PrivateSpace? = nil) -> Bool {
        saving() || isOn(for: url, in: space)
    }

    static func holdsAutoplay(for url: URL? = nil, in space: PrivateSpace? = nil) -> Bool {
        shared.holdsAutoplay(for: url, in: space)
    }

    /// The switch, for every page.
    var isOn: Bool { choices.isOn }

    /// The sites it's off for, in everyday tabs.
    var sitesOff: [String] { choices.kept.sites }

    /// For a page: on, unless its site is one you've turned it off for.
    func isOn(for url: URL?, in space: PrivateSpace?) -> Bool {
        read(space).isOn(for: SiteStore.site(of: url), privately: space != nil)
    }

    func setOn(_ on: Bool) {
        guard on != choices.isOn else { return }
        choices.isOn = on
        save()
    }

    /// On or off for one site, the page's.
    func set(_ on: Bool, for url: URL?, in space: PrivateSpace?) {
        guard let site = SiteStore.site(of: url) else { return }
        _ = read(space)
        choices.set(on, for: site, privately: space != nil)
        save(private: space != nil)
    }

    /// Back on for a site you'd left out, from Settings.
    func restore(_ site: String) {
        choices.set(true, for: site, privately: false)
        save()
    }

    /// A tab's web view, to follow Quiet as it changes.
    func watch(_ tab: Tab) {
        tabs.add(tab)
    }

    /// The choices, with a finished private session's forgotten.
    private func read(_ space: PrivateSpace?) -> QuietChoices {
        if let space, space.tabs !== session {
            choices.endPrivate()
            session = space.tabs
        }
        return choices
    }

    private func save(private: Bool = false) {
        if !`private`, let data = try? JSONEncoder().encode(choices.kept) { defaults.set(data, forKey: Self.key) }
        tabs.allObjects.forEach { $0.quietChanged() }
    }
}
