// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import Foundation

/// What Reader remembers. How its text is set, in UserDefaults
/// "reader.style", for everything you read. The sites that always open in
/// Reader (FieldKit's ReaderSites), by registrable domain, in "reader.always"
/// for everyday tabs; a private session's only in memory, gone with it. And
/// where you were in each tab's article, in memory only, for as long as the
/// tab lasts.
@MainActor final class ReaderStore {
    static let shared = ReaderStore()
    static let styleKey = "reader.style"
    static let sitesKey = "reader.always"

    private let defaults: UserDefaults
    private var sites: ReaderSites
    /// The private session the private choices are for: once it's wiped,
    /// the next starts again from everyday's.
    private weak var session: Tabs?
    /// How far down each tab's article you'd read, by its address.
    private let places = NSMapTable<Tab, Place>.weakToStrongObjects()

    private final class Place {
        let url: URL
        let fraction: Double
        init(url: URL, fraction: Double) {
            self.url = url
            self.fraction = fraction
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        sites = ReaderSites(kept: Set(defaults.stringArray(forKey: Self.sitesKey) ?? []))
    }

    var style: ReaderStyle {
        get { defaults.data(forKey: Self.styleKey).flatMap { try? JSONDecoder().decode(ReaderStyle.self, from: $0) } ?? ReaderStyle() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.styleKey) }
    }

    func always(for url: URL?, in space: PrivateSpace?) -> Bool {
        guard let site = SiteStore.site(of: url) else { return false }
        return read(space).always(site, privately: space != nil)
    }

    func setAlways(_ on: Bool, for url: URL?, in space: PrivateSpace?) {
        guard let site = SiteStore.site(of: url) else { return }
        _ = read(space)
        sites.set(on, for: site, privately: space != nil)
        if space == nil { defaults.set(sites.kept.sorted(), forKey: Self.sitesKey) }
    }

    /// Where you left the tab's article, from 0 to 1, if it's the same one.
    func place(in tab: Tab, for url: URL) -> Double? {
        places.object(forKey: tab).flatMap { $0.url == url ? $0.fraction : nil }
    }

    func keep(_ fraction: Double, in tab: Tab, for url: URL) {
        places.setObject(Place(url: url, fraction: fraction), forKey: tab)
    }

    /// The choices, with a finished private session's forgotten.
    private func read(_ space: PrivateSpace?) -> ReaderSites {
        if let space, space.tabs !== session {
            sites.endPrivate()
            session = space.tabs
        }
        return sites
    }
}
