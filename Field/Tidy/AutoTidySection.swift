import SwiftUI

/// Settings' switch for automatic Tidy (AutoTidy), and plainly what it does
/// either way. On until it's turned off.
struct AutoTidySection: View {
    @AppStorage(AutoTidy.key) private var on = true

    var body: some View {
        Segmented(options: [(true, "On"), (false, "Off")], selection: $on)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings.autoTidy")
        Text(Self.note(on: on))
            .ramp(.caption)
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("settings.autoTidy.note")
    }

    static func note(on: Bool) -> String {
        guard on else { return "Tabs stay where you put them. Tidy is still in the tab grid when you want it." }
        return "New tabs join the group they clearly belong to, with an Undo. "
            + "The grid offers a group when tabs share a theme, and Field says when a page is open twice. "
            + "All worked out on this phone, never in Private, and paused in Low Power Mode."
    }
}
