// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import SwiftUI

/// Where you have been, newest first, a day at a time: a field to find a
/// page by its title or address, and the pages. Tap one to open it in the
/// tab on screen; swipe it away to forget it. Clear takes a range.
struct HistoryView: View {
    let history: HistoryStore
    /// A page was chosen; the caller opens it and closes this.
    var onOpen: (URL) -> Void
    /// Clear History has run (ClearHistory).
    var onCleared: () -> Void
    var onDone: () -> Void

    @State private var text = ""
    @State private var clearing = false
    @State private var swipes = SwipeWatch()

    var body: some View {
        VStack(spacing: 12) {
            header
            search
            list
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.ground)
        .clearHistory(history, isPresented: $clearing, onCleared: onCleared)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history")
    }

    // MARK: - parts

    private var header: some View {
        HStack {
            Text("History").ramp(.heading)
            Spacer()
            Button("Clear") { clearing = true }
                .buttonStyle(.plain)
                .ramp(.row)
                .foregroundStyle(history.history.isEmpty ? Palette.muted : Palette.ink)
                .disabled(history.history.isEmpty)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityIdentifier("history.clear")
            Button("Done", action: onDone)
                .buttonStyle(.plain)
                .ramp(.row)
                .fontWeight(.medium)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .padding(.leading, 12)
                .accessibilityIdentifier("history.done")
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .ramp(.row)
                .foregroundStyle(Palette.muted)
            TextField("Search history", text: $text)
                .ramp(.row)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("history.search")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .ramp(.row)
                        .foregroundStyle(Palette.faint)
                        .frame(minWidth: 32, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Palette.wash, in: .corner(Radius.filter))
        .padding(.horizontal, 16)
    }

    private var list: some View {
        let days = TraceDay.group(history.history.everything(matching: text))
        let now = Date.now
        return List {
            ForEach(days) { day in
                Section {
                    label(day.heading(now: now))
                    ForEach(day.traces) { trace in
                        // A tap while another row's actions are open only closes them.
                        TraceRow(trace: trace) { if !swipes.wasOpen { onOpen(trace.url) } }
                            .swipeWatch(swipes)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    history.forget(trace.key)
                                }
                            }
                            .contextMenu {
                                Button("Open", systemImage: "arrow.up.forward") { onOpen(trace.url) }
                                Button("Copy Link", systemImage: "link") { UIPasteboard.general.url = trace.url }
                                Button("Delete", systemImage: "trash", role: .destructive) { history.forget(trace.key) }
                            }
                            .accessibilityIdentifier("history.row.\(trace.key)")
                            .row()
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .environment(\.defaultMinListRowHeight, 44)
        .overlay {
            if days.isEmpty {
                Text(text.isEmpty ? "Nowhere yet." : "Nothing in history matches.")
                    .ramp(.message)
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .padding(.bottom, 80)
                    .accessibilityIdentifier("history.empty")
            }
        }
        .accessibilityIdentifier("history.list")
    }

    /// A day's heading, as a row of its own, as Saved's are: a section's
    /// header would stay pinned, the rows showing through it.
    private func label(_ title: String) -> some View {
        Text(title)
            .ramp(.label)
            .foregroundStyle(Palette.muted)
            .padding(.leading, 6)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
            .row()
            .listRowSeparator(.hidden)
    }
}

private struct TraceRow: View {
    let trace: History.Trace
    let open: () -> Void

    @ScaledMetric(relativeTo: .callout) private var mark: CGFloat = 32

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                SiteMark(url: trace.url, size: mark)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(trace.title.isEmpty ? trace.key : trace.title)
                        .ramp(.row)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(trace.key)
                            .truncationMode(.middle)
                        Text("·")
                        Text(trace.last, format: .dateTime.hour().minute())
                    }
                    .ramp(.caption)
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(SavedPress())
    }
}

private extension View {
    /// A list row drawn as Saved draws them.
    func row() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10))
            .listRowBackground(Palette.ground)
            .listRowSeparatorTint(Palette.hairline)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 56 }
    }
}
