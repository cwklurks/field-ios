// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Quiet: pages don't interrupt you. One switch for every page, and the
/// sites you've turned it off for, by registrable domain. Turning the switch
/// off keeps those sites, so they're still left out when it's back on.
public struct QuietSettings: Codable, Equatable, Sendable {
    public var isOn = false
    /// Sites Quiet is off for while it's on.
    public private(set) var off: Set<String> = []

    public init(isOn: Bool = false, off: Set<String> = []) {
        self.isOn = isOn
        self.off = off
    }

    /// The sites left out, in order, for Settings to list.
    public var sites: [String] { off.sorted() }

    public func isOn(for site: String?) -> Bool {
        guard isOn else { return false }
        guard let site else { return true }
        return !off.contains(site)
    }

    public mutating func set(_ on: Bool, for site: String) {
        if on { off.remove(site) } else { off.insert(site) }
    }
}

/// Everyday's Quiet, which is kept, and a private session's sites, which
/// never are: Private starts from everyday's, and a site changed there is
/// Private's own until the session ends. The switch is the same in both,
/// since it says nothing about where you've been.
public struct QuietChoices: Equatable, Sendable {
    /// What's written down.
    public private(set) var kept: QuietSettings
    private var privateSites: [String: Bool] = [:]

    public init(kept: QuietSettings = QuietSettings()) {
        self.kept = kept
    }

    public var isOn: Bool {
        get { kept.isOn }
        set { kept.isOn = newValue }
    }

    public func isOn(for site: String?, privately: Bool) -> Bool {
        guard privately, let site, let own = privateSites[site] else { return kept.isOn(for: site) }
        return kept.isOn && own
    }

    public mutating func set(_ on: Bool, for site: String, privately: Bool) {
        if privately { privateSites[site] = on } else { kept.set(on, for: site) }
    }

    /// The private session is over: what it set goes with it.
    public mutating func endPrivate() { privateSites = [:] }
}
