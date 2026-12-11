// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI
import UIKit

/// Quiet's mark: a bell with a line through it, small and muted, before the
/// host while Quiet is on for the page, and beside its switch.
struct QuietMark: View {
    var body: some View {
        Image(systemName: QuietMark.symbol)
            .ramp(.caption)
            .foregroundStyle(Palette.muted)
            .accessibilityLabel("Quiet")
    }

    static let symbol = "bell.slash"

    static func image(pointSize: CGFloat, weight: UIImage.SymbolWeight = .medium) -> UIImage? {
        UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: weight))
    }
}
