// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import SwiftUI

/// Settings › Quiet: the switch, what it does in a sentence, and the sites
/// it's off for, each with a way to put it back.
struct QuietSection: View {
    var quiet = Quiet.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Segmented(options: [(true, "On"), (false, "Off")],
                      selection: Binding(get: { quiet.isOn }, set: { quiet.setOn($0) }))
            Text(quiet.isOn ? Self.on : Self.off)
                .ramp(.caption)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
            if !quiet.sitesOff.isEmpty {
                Text("Off on").ramp(.caption).foregroundStyle(Palette.muted).padding(.top, 8)
                VStack(spacing: 0) {
                    ForEach(Array(quiet.sitesOff.enumerated()), id: \.element) { index, site in
                        if index > 0 { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 14) }
                        row(site)
                    }
                }
                .background(Palette.raised, in: .corner(Radius.card))
                .overlay(RoundedRectangle.corner(Radius.card).strokeBorder(Palette.hairline, lineWidth: 1))
                .transition(.opacity)
            }
        }
        .animation(Motion.calm(Motion.settle), value: quiet.sitesOff)
        .animation(Motion.calm(Motion.quick), value: quiet.isOn)
    }

    private func row(_ site: String) -> some View {
        HStack(spacing: 12) {
            Text(site)
                .ramp(.row)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            Button("Turn On") { quiet.restore(site) }
                .buttonStyle(.plain)
                .ramp(.row)
                .fontWeight(.medium)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityLabel("Turn On Quiet on \(site)")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
    }

    static let on = "Nothing plays by itself, cookie banners are hidden, and pages can't ask for the camera, the microphone or an answer. Private tabs too. A hidden banner is never answered for you."
    static let off = "Pages play, ask and show their banners as they like. Quiet is also in the address's long-press menu."
}
