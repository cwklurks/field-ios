// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import UIKit

/// Reader's colours for each theme, in Palette's roles. Auto is Palette
/// itself, so it follows the app's look. Paper and night are fixed, one
/// light and one dark, and nothing else in the app uses them.
struct ReaderColours {
    let ground: UIColor
    let ink: UIColor
    /// Text a step back from the ink: a quote, a caption.
    let soft: UIColor
    let muted: UIColor
    let faint: UIColor
    let hairline: UIColor
    let wash: UIColor
    /// The look it's drawn in, for the controls over it; unspecified follows the app.
    let style: UIUserInterfaceStyle
    /// The pill's fill in the solid look: a step up from the ground.
    var raised: UIColor {
        switch style {
        case .light: Self.rgb(0.99, 0.975, 0.945)
        case .dark: wash
        default: Palette.UI.raised
        }
    }

    static func of(_ theme: ReaderStyle.Theme) -> ReaderColours {
        switch theme {
        case .auto:
            ReaderColours(ground: Palette.UI.ground, ink: Palette.UI.ink, soft: pair(0.30, 0.78),
                          muted: Palette.UI.muted, faint: Palette.UI.faint, hairline: Palette.UI.hairline,
                          wash: Palette.UI.wash, style: .unspecified)
        case .paper:
            // Warm, like uncoated paper, with brown-black ink: easier than
            // white for a long read in daylight.
            ReaderColours(ground: rgb(0.965, 0.941, 0.894), ink: rgb(0.20, 0.17, 0.13), soft: rgb(0.36, 0.31, 0.25),
                          muted: rgb(0.53, 0.48, 0.40), faint: rgb(0.80, 0.75, 0.66), hairline: rgb(0.89, 0.85, 0.78),
                          wash: rgb(0.925, 0.894, 0.835), style: .light)
        case .night:
            // Black for an OLED screen in the dark, and grey ink rather than
            // white, which glares there.
            ReaderColours(ground: rgb(0, 0, 0), ink: rgb(0.76, 0.76, 0.75), soft: rgb(0.62, 0.62, 0.61),
                          muted: rgb(0.47, 0.47, 0.46), faint: rgb(0.24, 0.24, 0.24), hairline: rgb(0.13, 0.13, 0.13),
                          wash: rgb(0.09, 0.09, 0.09), style: .dark)
        }
    }

    /// CSS custom properties for these colours as drawn in `style`.
    func css(in style: UIUserInterfaceStyle) -> String {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let roles: [(String, UIColor)] = [
            ("ground", ground), ("ink", ink), ("soft", soft), ("muted", muted),
            ("faint", faint), ("hairline", hairline), ("wash", wash),
        ]
        return roles.map { "--\($0.0): \(Self.hex($0.1.resolvedColor(with: traits)));" }.joined(separator: " ")
    }

    private static func hex(_ colour: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        let byte = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(red: r, green: g, blue: b, alpha: 1)
    }

    private static func pair(_ light: CGFloat, _ dark: CGFloat) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? rgb(dark, dark, dark) : rgb(light, light, light) }
    }
}
