// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// The mark at the end of a row that opens something else. One look
/// everywhere: Settings, Saved's folders, Focus's last time.
struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .ramp(.caption)
            .fontWeight(.semibold)
            .foregroundStyle(Palette.faint)
            .accessibilityHidden(true)
    }
}
