// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// The sites that always open in Reader, by registrable domain. Everyday's
/// are kept; a private session starts from them, and what it changes is its
/// own until the session ends, like SiteChoices.
public struct ReaderSites: Equatable, Sendable {
    /// What's written down.
    public private(set) var kept: Set<String>
    private var privateSites: [String: Bool] = [:]

    public init(kept: Set<String> = []) {
        self.kept = kept
    }

    public func always(_ site: String, privately: Bool) -> Bool {
        if privately, let choice = privateSites[site] { return choice }
        return kept.contains(site)
    }

    public mutating func set(_ on: Bool, for site: String, privately: Bool) {
        if privately {
            privateSites[site] = on
        } else if on {
            kept.insert(site)
        } else {
            kept.remove(site)
        }
    }

    /// The private session is over: what it set goes with it.
    public mutating func endPrivate() { privateSites = [:] }
}
