// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// What a cookieless visit to a link found: the few things a page script
/// can see, and what the response said. The app's script writes the JSON
/// this decodes from; `LinkVerdict` reads it. A key the script left out
/// reads as nothing found.
public struct PageFacts: Codable, Equatable, Sendable {
    /// The link as it was asked for, and where it ended up after redirects.
    public var requested: URL?
    public var final: URL?
    /// The main document's HTTP status, and its headers, lowercased.
    public var status: Int?
    public var headers: [String: String]
    public var title: String
    /// Words of visible text on the page.
    public var words: Int
    /// Visible password fields.
    public var passwordFields: Int
    /// Each `application/ld+json` script's text.
    public var jsonLD: [String]
    /// `article:content_tier`: free, metered or locked.
    public var contentTier: String?
    /// Hosts the page's scripts and frames point at, loaded or not.
    public var scriptHosts: [String]
    /// Hosts whose loads failed: with the blocker on, mostly what it stopped.
    public var failedHosts: [String]
    /// Bytes over the wire, as far as Resource Timing tells (a cross-origin
    /// resource without Timing-Allow-Origin counts as nothing), and how many
    /// requests.
    public var bytes: Int
    public var requests: Int
    /// The ids and class names of visible elements, lowercased.
    public var markers: [String]
    /// Frame names, such as the TCF stub's `__tcfapiLocator`.
    public var frames: [String]
    /// Fixed elements over a good part of the screen.
    public var cover: [Cover]
    /// The page has turned scrolling off, as a modal wall does.
    public var scrollLocked: Bool

    public struct Cover: Codable, Equatable, Sendable {
        public var markers: [String]
        /// The share of the screen it covers, 0 to 1.
        public var coverage: Double

        public init(markers: [String], coverage: Double) {
            self.markers = markers
            self.coverage = coverage
        }
    }

    public init(requested: URL? = nil, final: URL? = nil, status: Int? = nil, headers: [String: String] = [:],
                title: String = "", words: Int = 0, passwordFields: Int = 0, jsonLD: [String] = [],
                contentTier: String? = nil, scriptHosts: [String] = [],
                failedHosts: [String] = [], bytes: Int = 0, requests: Int = 0, markers: [String] = [],
                frames: [String] = [], cover: [Cover] = [], scrollLocked: Bool = false) {
        self.requested = requested
        self.final = final
        self.status = status
        self.headers = headers
        self.title = title
        self.words = words
        self.passwordFields = passwordFields
        self.jsonLD = jsonLD
        self.contentTier = contentTier
        self.scriptHosts = scriptHosts
        self.failedHosts = failedHosts
        self.bytes = bytes
        self.requests = requests
        self.markers = markers
        self.frames = frames
        self.cover = cover
        self.scrollLocked = scrollLocked
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            requested: try c.decodeIfPresent(URL.self, forKey: .requested),
            final: try c.decodeIfPresent(URL.self, forKey: .final),
            status: try c.decodeIfPresent(Int.self, forKey: .status),
            headers: try c.decodeIfPresent([String: String].self, forKey: .headers) ?? [:],
            title: try c.decodeIfPresent(String.self, forKey: .title) ?? "",
            words: try c.decodeIfPresent(Int.self, forKey: .words) ?? 0,
            passwordFields: try c.decodeIfPresent(Int.self, forKey: .passwordFields) ?? 0,
            jsonLD: try c.decodeIfPresent([String].self, forKey: .jsonLD) ?? [],
            contentTier: try c.decodeIfPresent(String.self, forKey: .contentTier),
            scriptHosts: try c.decodeIfPresent([String].self, forKey: .scriptHosts) ?? [],
            failedHosts: try c.decodeIfPresent([String].self, forKey: .failedHosts) ?? [],
            bytes: try c.decodeIfPresent(Int.self, forKey: .bytes) ?? 0,
            requests: try c.decodeIfPresent(Int.self, forKey: .requests) ?? 0,
            markers: try c.decodeIfPresent([String].self, forKey: .markers) ?? [],
            frames: try c.decodeIfPresent([String].self, forKey: .frames) ?? [],
            cover: try c.decodeIfPresent([Cover].self, forKey: .cover) ?? [],
            scrollLocked: try c.decodeIfPresent(Bool.self, forKey: .scrollLocked) ?? false
        )
    }
}
