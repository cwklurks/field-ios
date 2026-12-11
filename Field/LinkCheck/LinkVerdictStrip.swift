// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import SwiftUI

/// The check's answer, in a strip along the foot of the link's preview,
/// apart from the page so it never reads as part of it: a quiet
/// "Checking…" first, then the verdict in its place. Its height is set from
/// the start, so the preview never jumps when the answer comes.
struct LinkVerdictStrip: View {
    let check: LinkCheck
    /// The mark grows with the words beside it.
    @ScaledMetric(relativeTo: .subheadline) private var glyph: CGFloat = 15

    var body: some View {
        HStack(spacing: 9) {
            mark
                .frame(width: glyph + 3, height: glyph + 3)
            words
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .contentTransition(.opacity)
            Spacer(minLength: 0)
        }
        .ramp(.toast)
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity)
        .background(Palette.wash)
        .overlay(alignment: .top) {
            Rectangle().fill(Palette.hairline).frame(height: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier("linkCheck.verdict")
    }

    @ViewBuilder private var mark: some View {
        switch check.state {
        case .done(let verdict):
            Image(systemName: Self.symbol(verdict))
                .font(.system(size: glyph, weight: .medium))
                .foregroundStyle(Self.tint(verdict.tone))
                .transition(.opacity)
        case .waiting:
            Image(systemName: "battery.25percent")
                .font(.system(size: glyph, weight: .medium))
                .foregroundStyle(Palette.muted)
                .transition(.opacity)
        case .checking:
            ProgressView()
                .controlSize(.mini)
                .tint(Palette.muted)
                .transition(.opacity)
        }
    }

    /// The first finding in ink, the second after it in grey.
    private var words: Text {
        let verdict: LinkVerdict
        switch check.state {
        case .waiting: return Text("Not checked in Low Power Mode").foregroundStyle(Palette.muted)
        case .checking: return Text("Checking…").foregroundStyle(Palette.muted)
        case .done(let done): verdict = done
        }
        let phrases = verdict.phrases
        let first = Text(phrases.first ?? "").foregroundStyle(verdict.tone == .quiet ? Palette.muted : Palette.ink)
        guard phrases.count > 1 else { return first }
        return Text("\(first)\(Text("  ·  \(phrases[1])").foregroundStyle(Palette.muted))")
    }

    private var label: String {
        switch check.state {
        case .waiting: return "Link not checked in Low Power Mode"
        case .checking: return "Checking the link"
        case .done(let verdict): return "Link check: " + verdict.phrases.joined(separator: ", ")
        }
    }

    static func symbol(_ verdict: LinkVerdict) -> String {
        switch verdict.findings.first {
        case .missing: "questionmark.circle"
        case .signIn: "person.crop.circle"
        case .paywall, .metered: "lock"
        case .cookieWall, .cookies: "hand.raised"
        case .heavy: "scalemass"
        case .trackers: "shield"
        case .clear: "checkmark.circle"
        case .unchecked, nil: "minus.circle"
        }
    }

    static func tint(_ tone: LinkVerdict.Tone) -> Color {
        switch tone {
        case .caution: Palette.unsafe
        case .clear: Palette.safe
        case .note, .quiet: Palette.muted
        }
    }
}
