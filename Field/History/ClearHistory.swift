// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import SwiftUI

/// Clear History, from Settings or the History screen: how far back, then
/// gone. Pages and past searches from then on, and every recently closed
/// tab with its picture (`onCleared`). Open tabs, Saved, cookies and
/// Private stay.
enum ClearHistory {
    static let title = "Clear history from…"
    static let message = "Pages and searches from then on go from this phone, with your recently closed tabs. "
        + "Open tabs, Saved and cookies stay."
}

extension View {
    func clearHistory(_ history: HistoryStore, isPresented: Binding<Bool>, onCleared: @escaping () -> Void) -> some View {
        confirmationDialog(ClearHistory.title, isPresented: isPresented, titleVisibility: .visible) {
            ForEach(ClearRange.allCases, id: \.self) { range in
                Button(range.title, role: .destructive) {
                    let start = range.start(now: .now)
                    onCleared()
                    Task { await history.forget(since: start) }
                }
            }
        } message: {
            Text(ClearHistory.message)
        }
    }
}
