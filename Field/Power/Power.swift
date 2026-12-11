// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Observation

/// Saving battery, on exactly while Low Power Mode is: there's no switch of
/// Field's own. While it's on, tabs sleep sooner (Sleep), nothing is built
/// ahead (a blank tab's web view, Tidy's model), pictures are written once
/// instead of on every change (Snapshots), and decorative motion is lighter
/// (Motion.light).
///
/// `Power.saving` is the one place to ask, for anything else that should
/// do less while it's on.
@Observable final class Power {
    static let shared = Power()

    /// Saving battery now.
    static var saving: Bool { shared.saving }

    private(set) var saving: Bool
    /// Hears each change once, on the main actor (Browser).
    @ObservationIgnored var changed: (Bool) -> Void = { _ in }
    @ObservationIgnored private let reads: () -> Bool
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    /// `reads` stands in for Low Power Mode in the tests.
    init(reads: @escaping () -> Bool = Power.lowPowerMode) {
        self.reads = reads
        saving = reads()
        observer = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Reads Low Power Mode again; says so if saving changed.
    func refresh() {
        let now = reads()
        guard now != saving else { return }
        saving = now
        changed(now)
    }

    /// Low Power Mode, or `-FieldPowerSaving YES|NO` from the launch
    /// arguments only: the simulator has no Low Power Mode, and the perf
    /// tests and screenshots need both.
    nonisolated static func lowPowerMode() -> Bool {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        if let forced = arguments["FieldPowerSaving"] {
            return (forced as? String).map { ["YES", "1", "true"].contains($0) } ?? (forced as? Bool ?? false)
        }
        return ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
