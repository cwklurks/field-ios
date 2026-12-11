// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import SwiftUI

/// Starting a session: the goal in a few words, how long, and Start. The
/// field has the keyboard as the sheet comes up, so the goal is typed
/// straight away and Return starts it. A goal with nothing in it is
/// refused with a shake, never an alert.
struct FocusStart: View {
    let focus: Focus
    /// Called to close, started or not.
    var onDone: () -> Void
    /// The last session's row, tapped.
    var onLast: () -> Void

    @State private var goal = ""
    @State private var length = FocusStart.remembered
    @State private var travel: CGFloat = 0
    @State private var refused = false
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Focus").ramp(.heading)
                Spacer()
                Button("Cancel") { onDone() }
                    .buttonStyle(.plain)
                    .ramp(.row)
                    .fontWeight(.medium)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityIdentifier("focus.start.cancel")
            }

            TextField("What are you working on?", text: $goal)
                .ramp(.row)
                .submitLabel(.go)
                .focused($typing)
                .onSubmit(start)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(Palette.wash, in: .corner(Radius.filter))
                .overlay {
                    RoundedRectangle.corner(Radius.filter)
                        .strokeBorder(refused ? Palette.unsafe.opacity(0.5) : .clear, lineWidth: 1)
                }
                .modifier(Shake(travel: travel))
                .accessibilityIdentifier("focus.start.goal")

            // All four in one track; chips to scroll once the text is
            // set large enough that "Until I stop" would wrap in its share.
            Group {
                if textSize >= .xLarge {
                    FocusLengths(length: $length)
                } else {
                    Segmented(options: FocusSession.Length.choices.map { ($0, $0.title) }, selection: $length)
                }
            }
            .sensoryFeedback(.selection, trigger: length)

            Text(Self.note)
                .ramp(.caption)
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: start) {
                Text("Start")
                    .ramp(.row)
                    .fontWeight(.semibold)
                    .foregroundStyle(Palette.ground)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Palette.ink, in: .corner(Radius.field))
                    .contentShape(.rect)
            }
            .buttonStyle(FocusPress())
            .accessibilityIdentifier("focus.start.go")

            if let last = focus.last {
                Button(action: onLast) {
                    HStack(spacing: 6) {
                        Text("Last time").foregroundStyle(Palette.ink)
                        Text(FocusSummary(last).brief).foregroundStyle(Palette.muted).lineLimit(1)
                        Spacer(minLength: 8)
                        Chevron()
                    }
                    .ramp(.caption)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(SavedPress())
                .padding(.horizontal, -8)
                .padding(.top, -6)
                .accessibilityIdentifier("focus.start.last")
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.ground)
        .onAppear { typing = true }
        .onChange(of: goal) { withAnimation(Motion.quick) { refused = false } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("focus.start")
    }

    static let note = "Pages that don't fit your goal can wait in Read later. Each one is checked on this phone, and Private is never watched."

    /// The length chosen last time, kept with the settings.
    static var remembered: FocusSession.Length {
        let minutes = UserDefaults.standard.integer(forKey: "focus.minutes")
        if minutes < 0 { return .open }
        return FocusSession.Length.choices.first { $0 == .minutes(minutes) } ?? .minutes(25)
    }

    private func start() {
        guard focus.start(goal: goal, length: length) else {
            refused = true
            travel = 0
            // The red edge says it; the shake is decoration (Motion.light).
            if !Motion.light {
                withAnimation(.easeOut(duration: 0.5)) { travel = 1 } completion: { travel = 0 }
            }
            typing = true
            return
        }
        if case .minutes(let n) = length { UserDefaults.standard.set(n, forKey: "focus.minutes") }
        else { UserDefaults.standard.set(-1, forKey: "focus.minutes") }
        onDone()
    }
}

/// The lengths as chips in a track that scrolls sideways, for text set
/// larger than four names fit across.
private struct FocusLengths: View {
    @Binding var length: FocusSession.Length
    @Namespace private var slide

    var body: some View {
        ChipTrack {
            ForEach(FocusSession.Length.choices, id: \.self) { option in
                Chip(title: option.title, chosen: option == length, slide: slide) {
                    withAnimation(Motion.calm(Motion.settle)) { length = option }
                }
            }
        }
    }
}
