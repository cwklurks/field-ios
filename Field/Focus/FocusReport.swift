// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import SwiftUI

/// How a session went: one sentence, the time and pages on topic against
/// off, the sites that pulled away, and the pages put off for later, each
/// a tap from open. For a session still running it's how it's going, with
/// End Focus under it; ending turns it into the summary where it stands.
struct FocusReport: View {
    let focus: Focus
    let saved: SavedStore
    /// A page from the later shelf, chosen, as the sheet goes.
    var onOpen: (URL) -> Void
    var onDone: () -> Void
    /// Forget, tapped: the sheet goes first, so it never empties on screen.
    var onForget: () -> Void
    /// False lays it out at its full height, for the sheet to measure.
    var scrolls = true

    var body: some View {
        // Read so that ending, or forgetting, redraws this.
        let running = focus.isOn
        VStack(spacing: 0) {
            if let report = focus.report {
                header(report.summary, running: running)
                if scrolls {
                    ScrollView { content(report.summary, running: running) }
                        .scrollEdgeEffectStyle(.soft, for: .top)
                        .scrollBounceBehavior(.basedOnSize)
                } else {
                    content(report.summary, running: running)
                }
            } else {
                // Forgotten while it was up: nothing left to say.
                Spacer()
            }
        }
        .overlay(alignment: .bottom) { if running { end } }
        .foregroundStyle(Palette.ink)
        .background(Palette.ground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("focus.report")
    }

    // MARK: - parts

    private func content(_ summary: FocusSummary, running: Bool) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            FocusSplit(summary: summary, running: running)
            if !summary.pulls.isEmpty { pulls(summary.pulls) }
            let shelf = later(summary)
            if !shelf.isEmpty { self.shelf(shelf) }
            if !running { keeping }
        }
        .padding(.horizontal, 22)
        .padding(.top, 20)
        .padding(.bottom, running ? 96 : 20)
    }

    private func header(_ summary: FocusSummary, running: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Focus").ramp(.heading)
                Spacer()
                Button("Done", action: onDone)
                    .buttonStyle(.plain)
                    .ramp(.row)
                    .fontWeight(.medium)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityIdentifier("focus.report.done")
            }
            HStack(spacing: 7) {
                if running, let mark = focus.mark { FocusMarkView(state: mark) }
                Text([(running ? focus.status : summary.length)?.firstCapital, summary.goal].compactMap { $0 }.joined(separator: " · "))
                    .lineLimit(2)
            }
            .ramp(.caption)
            .foregroundStyle(Palette.muted)
            .accessibilityIdentifier("focus.report.goal")
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
    }

    private func pulls(_ pulls: [FocusSummary.Pull]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Pulled you away").ramp(.label).foregroundStyle(Palette.muted).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(pulls) { pull in
                    HStack(spacing: 12) {
                        if let url = URL(string: "https://\(pull.site)/") {
                            SiteMark(url: url, size: 32).accessibilityHidden(true)
                        }
                        // On one line, or the figures under the name when the text is large.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                Text(pull.site).ramp(.row).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(pull.line).ramp(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pull.site).ramp(.row).lineLimit(1)
                                Text(pull.line).ramp(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(minHeight: 48)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityIdentifier("focus.report.pulls")
    }

    private func shelf(_ pages: [SavedPage]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Saved for later").ramp(.label).foregroundStyle(Palette.muted).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(pages) { page in
                    Button { onOpen(page.url) } label: {
                        HStack(spacing: 12) {
                            SiteMark(url: page.url, size: 32).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(page.title).ramp(.row).foregroundStyle(Palette.ink).lineLimit(1)
                                Text(page.host).ramp(.caption).foregroundStyle(Palette.muted).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(minHeight: 56)
                        .contentShape(.rect)
                    }
                    .buttonStyle(SavedPress())
                    .accessibilityIdentifier("focus.report.later")
                }
            }
            .padding(.horizontal, -8)
        }
    }

    /// How long this is kept, said where it's kept, with the way to drop it now.
    private var keeping: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Kept on this phone for a week, or until your next session.")
                .ramp(.caption)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Forget", action: onForget)
                .buttonStyle(.plain)
                .ramp(.caption)
                .fontWeight(.medium)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                // A full-size target that doesn't push the lines around it apart.
                .padding(.vertical, -12)
                .accessibilityIdentifier("focus.report.forget")
        }
    }

    private var end: some View {
        Button {
            withAnimation(Motion.calm(Motion.settle)) { focus.end() }
        } label: {
            Text("End Focus")
                .ramp(.row)
                .fontWeight(.semibold)
                .foregroundStyle(Palette.ground)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Palette.ink, in: .corner(Radius.field))
                .contentShape(.rect)
        }
        .buttonStyle(FocusPress())
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Palette.ground)
        .accessibilityIdentifier("focus.report.end")
    }

    /// The pages put off this session that are still saved, in the order
    /// they were put off.
    private func later(_ summary: FocusSummary) -> [SavedPage] {
        summary.later.compactMap { id in saved.saved.pages.first { $0.id == id } }
    }
}

/// The sentence, then on topic against off as one bar and two figures.
private struct FocusSplit: View {
    let summary: FocusSummary
    let running: Bool
    /// The bar fills from nothing as the sheet comes up.
    @State private var grown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(running ? summary.soFar : summary.headline)
                .ramp(.title)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("focus.report.headline")
            if let share = summary.onShare {
                GeometryReader { space in
                    let gap: CGFloat = share > 0 && share < 1 ? 3 : 0
                    let on = grown ? max(share > 0 ? 8 : 0, (space.size.width - gap) * share) : 0
                    HStack(spacing: grown ? gap : 0) {
                        Capsule().fill(Palette.ink).frame(width: min(on, space.size.width))
                        Capsule().fill(Palette.faint)
                    }
                }
                .frame(height: 8)
                .accessibilityHidden(true)
                HStack(alignment: .top, spacing: 12) {
                    figure("On topic", summary.onLine, Palette.ink)
                    figure("Off topic", summary.offLine, Palette.faint)
                }
            } else {
                Text("Pages you open during a session are counted here.")
                    .ramp(.row)
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            withAnimation(Motion.calm(Motion.glide).delay(0.12)) { grown = true }
        }
    }

    private func figure(_ name: String, _ line: String, _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(colour).frame(width: 8, height: 8)
                Text(name).ramp(.label).foregroundStyle(Palette.muted)
            }
            Text(line).ramp(.row).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private extension String {
    /// "under a minute" at the head of a line.
    var firstCapital: String { prefix(1).uppercased() + dropFirst() }
}
