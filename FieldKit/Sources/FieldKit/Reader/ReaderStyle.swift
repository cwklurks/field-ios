// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// How Reader sets its text: the size, serif or sans, and the page's colours.
/// One for everything you read, kept like any other setting.
public struct ReaderStyle: Codable, Equatable, Sendable {
    public enum Face: String, Codable, CaseIterable, Sendable {
        case serif, sans
    }

    public enum Theme: String, Codable, CaseIterable, Sendable {
        /// Field's own light or dark, as the app is.
        case auto
        /// Warm paper, for long reads in daylight.
        case paper
        /// Near black, for the dark.
        case night
    }

    /// Text sizes in points at the phone's default text size; the app scales
    /// them with Dynamic Type.
    public static let sizes: [Double] = [15, 16, 17, 18, 19, 20, 22, 24, 26, 29, 32]
    static let defaultIndex = 4

    public var sizeIndex = ReaderStyle.defaultIndex
    public var face = Face.serif
    public var theme = Theme.auto

    public init() {}

    public var size: Double { Self.sizes[min(max(sizeIndex, 0), Self.sizes.count - 1)] }
    public var canGrow: Bool { sizeIndex < Self.sizes.count - 1 }
    public var canShrink: Bool { sizeIndex > 0 }

    public mutating func larger() { sizeIndex = min(max(sizeIndex, 0) + 1, Self.sizes.count - 1) }
    public mutating func smaller() { sizeIndex = max(min(sizeIndex, Self.sizes.count - 1) - 1, 0) }

    /// Line height as a multiple of the size: open at body sizes, a little
    /// tighter as the type grows, and a touch more for serif, whose
    /// x-height is smaller.
    public static func lineHeight(size: Double, face: Face) -> Double {
        let base = face == .serif ? 1.62 : 1.55
        let tighten = min(max((size - 19) / (32 - 19), 0), 1) * 0.12
        return ((base - tighten) * 100).rounded() / 100
    }
}
