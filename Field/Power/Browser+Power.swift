// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

extension Browser {
    /// Said once, the first time saving starts; Settings says it after that.
    static let savingToast = "Saving battery while Low Power Mode is on."
    static let powerToldKey = "power.told"

    /// Low Power Mode came on or went off: the tabs sleep to the new rule
    /// now, not at the next switch, and the first time it comes on, a toast.
    func powerChanged() {
        everyday.powerChanged()
        privateSpace.tabs?.powerChanged()
        tellSaving()
    }

    /// The first time saving is on, at a change or at launch: a toast.
    func tellSaving() {
        guard power.saving, !UserDefaults.standard.bool(forKey: Self.powerToldKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.powerToldKey)
        toaster.show(Self.savingToast)
    }
}
