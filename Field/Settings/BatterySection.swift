// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// What Low Power Mode does to Field. Nothing to choose: it follows the
/// phone's own switch, so this only says what's happening.
struct BatterySection: View {
    var power = Power.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // While it's on, said as a state, the way a row is; otherwise
            // only what would happen.
            if power.saving {
                Text("Saving battery").ramp(.row)
            }
            Text(Self.note(saving: power.saving))
                .ramp(.caption)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("settings.battery")
    }

    static func note(saving: Bool) -> String {
        saving
            ? "Low Power Mode is on, so tabs sleep sooner and motion is lighter."
            : "When Low Power Mode is on, Field saves battery too: tabs sleep sooner, motion is lighter."
    }
}
