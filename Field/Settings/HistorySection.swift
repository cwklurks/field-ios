// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import SwiftUI

/// Settings' History: the list of where you have been, Clear History with a
/// range, and Clear Cookies and Website Data, each behind a confirmation.
struct HistorySection: View {
    let history: HistoryStore
    /// A page chosen in the list: Settings goes and the page opens.
    let open: (URL) -> Void
    /// Clear History has run: recently closed tabs go too.
    let cleared: () -> Void

    @State private var showing = false
    @State private var clearing = false
    @State private var asking = false
    @State private var wiped = false
    @AppStorage("look") private var look: Look = .system

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { showing = true } label: {
                HStack {
                    Text("Show History").ramp(.row)
                    Spacer()
                    Chevron()
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.history")

            Button { clearing = true } label: {
                Text("Clear History…")
                    .ramp(.row)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.clearHistory")
            .clearHistory(history, isPresented: $clearing, onCleared: cleared)

            Button { asking = true } label: {
                Text("Clear Cookies and Website Data…")
                    .ramp(.row)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.clearData")
            .confirmationDialog("Clear cookies and website data?", isPresented: $asking, titleVisibility: .visible) {
                Button("Clear Cookies and Data", role: .destructive) {
                    Task {
                        await WebsiteData.clear()
                        withAnimation(Motion.quick) { wiped = true }
                    }
                }
            } message: {
                Text("Sites you're signed in to will ask again. Open tabs keep their pages. History and Private stay.")
            }

            Text(wiped ? "Cookies and website data cleared." : Self.note)
                .ramp(.caption)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .sheet(isPresented: $showing) {
            HistoryView(history: history, onOpen: open, onCleared: cleared) { showing = false }
                .tint(Palette.ink)
                .dynamicTypeSize(...Ramp.cap)
                .preferredColorScheme(look.scheme)
        }
    }

    static let note = "Where you have been is kept on this phone, for the field to offer again. Never in Private."
}
