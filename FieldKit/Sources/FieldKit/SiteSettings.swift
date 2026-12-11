// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// What you've asked of a site: how far its pages are zoomed, and whether it
/// gets its desktop version. Kept by site, the way the app spells one (its
/// registrable domain), so a setting on one page covers the rest of the site.
/// A site back at its defaults isn't kept at all.
public struct SiteSettings: Codable, Equatable, Sendable {
    public struct Site: Codable, Equatable, Sendable {
        public var zoom: Double = 1
        public var desktop = false

        public init() {}

        var isDefault: Bool { self == Site() }
    }

    /// Safari's steps, 50% to 300%.
    public static let zoomSteps: [Double] = [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3]

    public private(set) var sites: [String: Site] = [:]

    public init() {}

    public func site(_ site: String) -> Site { sites[site] ?? Site() }

    public func zoom(for site: String) -> Double { self.site(site).zoom }
    public func isDesktop(_ site: String) -> Bool { self.site(site).desktop }
    public func canZoomIn(_ site: String) -> Bool { zoom(for: site) < Self.zoomSteps.last! }
    public func canZoomOut(_ site: String) -> Bool { zoom(for: site) > Self.zoomSteps.first! }

    public mutating func zoomIn(_ site: String) { change(site) { $0.zoom = Self.step(from: $0.zoom, by: 1) } }
    public mutating func zoomOut(_ site: String) { change(site) { $0.zoom = Self.step(from: $0.zoom, by: -1) } }
    public mutating func resetZoom(_ site: String) { change(site) { $0.zoom = 1 } }
    public mutating func setDesktop(_ on: Bool, for site: String) { change(site) { $0.desktop = on } }

    /// The next step up (`by` 1) or down (-1) from a zoom, which needn't be
    /// one of the steps itself; at either end, the end.
    public static func step(from zoom: Double, by direction: Int) -> Double {
        let next = direction > 0 ? zoomSteps.first { $0 > zoom + 0.001 } : zoomSteps.last { $0 < zoom - 0.001 }
        return next ?? (direction > 0 ? zoomSteps.last! : zoomSteps.first!)
    }

    mutating func set(_ value: Site, for site: String) {
        sites[site] = value.isDefault ? nil : value
    }

    private mutating func change(_ site: String, _ apply: (inout Site) -> Void) {
        var value = self.site(site)
        apply(&value)
        set(value, for: site)
    }
}

/// Everyday's settings, which are kept, and a private session's, which never
/// are. Private starts from what everyday tabs have; a site changed in
/// Private is Private's own from then on, until the session ends.
public struct SiteChoices: Equatable, Sendable {
    /// What's written down.
    public private(set) var kept: SiteSettings
    private var privateSites: [String: SiteSettings.Site] = [:]

    public init(kept: SiteSettings = SiteSettings()) {
        self.kept = kept
    }

    public func site(_ site: String, privately: Bool) -> SiteSettings.Site {
        privately ? privateSites[site] ?? kept.site(site) : kept.site(site)
    }

    public func zoom(for site: String, privately: Bool) -> Double { self.site(site, privately: privately).zoom }
    public func isDesktop(_ site: String, privately: Bool) -> Bool { self.site(site, privately: privately).desktop }

    public mutating func zoomIn(_ site: String, privately: Bool) {
        change(site, privately) { $0.zoom = SiteSettings.step(from: $0.zoom, by: 1) }
    }

    public mutating func zoomOut(_ site: String, privately: Bool) {
        change(site, privately) { $0.zoom = SiteSettings.step(from: $0.zoom, by: -1) }
    }

    public mutating func resetZoom(_ site: String, privately: Bool) { change(site, privately) { $0.zoom = 1 } }

    public mutating func setDesktop(_ on: Bool, for site: String, privately: Bool) {
        change(site, privately) { $0.desktop = on }
    }

    /// The private session is over: what it set goes with it.
    public mutating func endPrivate() { privateSites = [:] }

    private mutating func change(_ site: String, _ privately: Bool, _ apply: (inout SiteSettings.Site) -> Void) {
        var value = self.site(site, privately: privately)
        apply(&value)
        if privately { privateSites[site] = value } else { kept.set(value, for: site) }
    }
}
