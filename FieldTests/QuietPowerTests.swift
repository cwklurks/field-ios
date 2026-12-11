import Foundation
import Testing
@testable import Field

/// Saving battery holds autoplay too, with Quiet off: one place asks.
@MainActor struct QuietPowerTests {
    private func quiet(saving: Bool) -> (Quiet, String) {
        let suite = "QuietPowerTests-\(UUID().uuidString)"
        return (Quiet(defaults: UserDefaults(suiteName: suite)!, saving: { saving }), suite)
    }

    @Test func savingHoldsAutoplayWithQuietOff() {
        let (quiet, suite) = quiet(saving: true)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        #expect(!quiet.isOn)
        #expect(quiet.holdsAutoplay(for: URL(string: "https://example.com/")))
        #expect(quiet.holdsAutoplay())
    }

    @Test func notSavingLeavesAutoplayToQuiet() {
        let (quiet, suite) = quiet(saving: false)
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        #expect(!quiet.holdsAutoplay(for: URL(string: "https://example.com/")))
    }
}
