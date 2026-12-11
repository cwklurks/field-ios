// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import SwiftUI

/// One long-pressed link's check, for as long as its menu is open: started
/// once the menu is on screen, so it never slows the menu down, and
/// cancelled when the menu goes. In Low Power Mode it waits to be asked
/// ("Check Link"), since it loads a whole page in the background.
///
/// Everyday tabs only. Private has no check: its promise is that a page is
/// fetched only when you open it, and a visit made for you, even a
/// cookieless one, is a request you didn't make.
@MainActor @Observable final class LinkCheck {
    enum State: Equatable {
        /// Low Power Mode, not yet asked.
        case waiting
        case checking
        case done(LinkVerdict)
    }

    let url: URL
    private(set) var state: State
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let make: (URL) -> LinkChecker

    /// Checks by itself unless the phone is saving power.
    var automatic: Bool { state != .waiting }

    init(_ url: URL, lowPower: Bool = LinkCheck.savingPower,
         make: @escaping (URL) -> LinkChecker = { LinkChecker(Guarded.stripped($0)) }) {
        self.url = url
        self.make = make
        state = lowPower ? .waiting : .checking
    }

    /// The menu is up: an automatic check starts now.
    func shown() {
        if state == .checking { begin() }
    }

    /// "Check Link", in Low Power Mode.
    func ask() {
        guard state == .waiting else { return }
        withAnimation(Motion.calm(Motion.settle)) { state = .checking }
        begin()
    }

    /// Saving battery (Power), or `-FieldLowPower YES` for the UI tour.
    /// From the launch arguments only.
    static var savingPower: Bool {
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        return Power.saving
            || (arguments["FieldLowPower"] != nil && UserDefaults.standard.bool(forKey: "FieldLowPower"))
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    /// What the page called itself, once checked: Read Later's title.
    private(set) var title: String?

    private func begin() {
        guard task == nil else { return }
        let checker = make(url)
        task = Task { [weak self] in
            let verdict = await checker.run()
            guard !Task.isCancelled, let self else { return }
            self.title = checker.title
            withAnimation(Motion.calm(Motion.settle)) { self.state = .done(verdict) }
        }
    }
}
