// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import SwiftUI

/// What an off-topic page gets during a session: not a block, a question.
/// The page fades back under a wash and a card rises over the bar: "This
/// can wait. Save it for after?" Save for later sends it to Read later and
/// takes it off screen; Open anyway brings it back, and its site isn't
/// asked about again. The bar stays as it is, so going somewhere else is
/// an answer too.
struct FocusPrompt: View {
    let browser: Browser

    /// Only over the page it's about, while that page is what's on screen.
    private var asking: Focus.Prompt? {
        guard !browser.privately, !browser.tabs.gridShown, !browser.fieldOpen else { return nil }
        return browser.focus.prompt(on: browser.tab)
    }

    var body: some View {
        // Always there, so the card has a parent to leave from (see Toast).
        ZStack(alignment: .bottom) {
            if let asking {
                // The page, set aside: it takes no touches until it's answered.
                Palette.ground.opacity(0.72)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .transition(.opacity)
                    .accessibilityHidden(true)
                FocusCard(goal: browser.focus.session?.goal ?? "", mark: browser.focus.mark ?? .open,
                          save: browser.focus.saveForLater, open: browser.focus.openAnyway)
                    .padding(.horizontal, Bar.margin)
                    .padding(.bottom, Bar.height + 14)
                    .transition(FocusCard.arrival)
                    .id(asking.site)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(asking != nil)
    }
}

/// The card: what the session is for, the one sentence, and the two answers.
struct FocusCard: View {
    let goal: String
    let mark: FocusMark.State
    var save: () -> Void
    var open: () -> Void

    /// Rises as a toast does.
    static var arrival: AnyTransition {
        UIAccessibility.isReduceMotionEnabled ? .opacity : .opacity.combined(with: .offset(y: 14))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    FocusMarkView(state: mark)
                    Text(goal).lineLimit(1)
                }
                .ramp(.caption)
                .foregroundStyle(Palette.muted)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Focus: \(goal)")
                Text("\(Text("This can wait.").fontWeight(.semibold)) Save it for after?")
                    .ramp(.message)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("focus.prompt.line")
            }
            // Side by side, or one over the other when the words need the room.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { answers }
                VStack(spacing: 8) { answers }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle.corner(Radius.panel)
                .fill(Palette.raised)
                .lift(.panel)
                .overlay(RoundedRectangle.corner(Radius.panel).strokeBorder(Palette.hairline, lineWidth: 1))
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("focus.prompt")
    }

    @ViewBuilder private var answers: some View {
        Button(action: save) {
            Text("Save for later")
                .ramp(.row)
                .fontWeight(.semibold)
                .lineLimit(1)
                .foregroundStyle(Palette.ground)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Palette.ink, in: .corner(Radius.filter))
                .contentShape(.rect)
        }
        .buttonStyle(FocusPress())
        .accessibilityIdentifier("focus.prompt.save")
        Button(action: open) {
            Text("Open anyway")
                .ramp(.row)
                .fontWeight(.medium)
                .lineLimit(1)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Palette.wash, in: .corner(Radius.filter))
                .contentShape(.rect)
        }
        .buttonStyle(FocusPress())
        .accessibilityIdentifier("focus.prompt.open")
    }
}

/// A filled button under a finger: a little quieter, on the frame after
/// the touch, and no other change.
struct FocusPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}
