import Foundation
import Testing
@testable import FieldKit

/// What you've asked of a site: its zoom and whether it gets the desktop
/// version. Kept by site, remembered for everyday tabs, forgotten with a
/// private session.
struct SiteSettingsTests {
    @Test func aSiteStartsAtItsDefaults() {
        let settings = SiteSettings()
        #expect(settings.zoom(for: "example.com") == 1)
        #expect(!settings.isDesktop("example.com"))
    }

    @Test func zoomStepsLikeSafari() {
        #expect(SiteSettings.zoomSteps == [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3])
        var settings = SiteSettings()
        settings.zoomIn("example.com")
        #expect(settings.zoom(for: "example.com") == 1.15)
        settings.zoomIn("example.com")
        #expect(settings.zoom(for: "example.com") == 1.25)
        settings.zoomOut("example.com")
        settings.zoomOut("example.com")
        settings.zoomOut("example.com")
        #expect(settings.zoom(for: "example.com") == 0.85)
    }

    @Test func zoomStopsAtTheEnds() {
        var settings = SiteSettings()
        for _ in 0..<20 { settings.zoomIn("a.com") }
        #expect(settings.zoom(for: "a.com") == 3)
        #expect(!settings.canZoomIn("a.com"))
        for _ in 0..<20 { settings.zoomOut("a.com") }
        #expect(settings.zoom(for: "a.com") == 0.5)
        #expect(!settings.canZoomOut("a.com"))
    }

    /// A zoom between two steps goes to the next one either way.
    @Test func betweenStepsGoesToTheNearestStepThatWay() {
        #expect(SiteSettings.step(from: 1.1, by: 1) == 1.15)
        #expect(SiteSettings.step(from: 1.1, by: -1) == 1)
        #expect(SiteSettings.step(from: 9, by: -1) == 3)
        #expect(SiteSettings.step(from: 0.1, by: 1) == 0.5)
    }

    @Test func resetForgetsTheZoomAndKeepsTheRest() {
        var settings = SiteSettings()
        settings.zoomIn("a.com")
        settings.setDesktop(true, for: "a.com")
        settings.resetZoom("a.com")
        #expect(settings.zoom(for: "a.com") == 1)
        #expect(settings.isDesktop("a.com"))
    }

    @Test func aSiteBackAtItsDefaultsIsntKept() {
        var settings = SiteSettings()
        settings.zoomIn("a.com")
        settings.setDesktop(true, for: "a.com")
        settings.zoomOut("a.com")
        settings.setDesktop(false, for: "a.com")
        #expect(settings.sites.isEmpty)
    }

    @Test func sitesAreSeparate() {
        var settings = SiteSettings()
        settings.setDesktop(true, for: "a.com")
        settings.zoomIn("b.com")
        #expect(settings.isDesktop("a.com"))
        #expect(!settings.isDesktop("b.com"))
        #expect(settings.zoom(for: "a.com") == 1)
    }

    @Test func roundTripsThroughJSON() throws {
        var settings = SiteSettings()
        settings.zoomIn("a.com")
        settings.setDesktop(true, for: "b.com")
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(SiteSettings.self, from: data) == settings)
    }

    // MARK: - everyday and private

    @Test func everydayChangesAreWhatsKept() {
        var choices = SiteChoices()
        choices.zoomIn("a.com", privately: false)
        choices.setDesktop(true, for: "a.com", privately: false)
        #expect(choices.kept.zoom(for: "a.com") == 1.15)
        #expect(choices.kept.isDesktop("a.com"))
    }

    @Test func privateChangesAreNeverKept() {
        var choices = SiteChoices()
        choices.zoomIn("a.com", privately: true)
        choices.setDesktop(true, for: "a.com", privately: true)
        #expect(choices.zoom(for: "a.com", privately: true) == 1.15)
        #expect(choices.isDesktop("a.com", privately: true))
        #expect(choices.kept.sites.isEmpty)
        // Nor do they show in everyday tabs.
        #expect(choices.zoom(for: "a.com", privately: false) == 1)
        #expect(!choices.isDesktop("a.com", privately: false))
    }

    @Test func privateStartsFromEverydays() {
        var choices = SiteChoices()
        choices.zoomIn("a.com", privately: false)
        choices.setDesktop(true, for: "a.com", privately: false)
        #expect(choices.zoom(for: "a.com", privately: true) == 1.15)
        #expect(choices.isDesktop("a.com", privately: true))
        // Changed in Private, it's Private's own from then on.
        choices.setDesktop(false, for: "a.com", privately: true)
        choices.resetZoom("a.com", privately: true)
        #expect(!choices.isDesktop("a.com", privately: true))
        #expect(choices.zoom(for: "a.com", privately: true) == 1)
        #expect(choices.kept.isDesktop("a.com"))
    }

    @Test func endingPrivateForgetsItsChanges() {
        var choices = SiteChoices()
        choices.zoomIn("a.com", privately: true)
        choices.endPrivate()
        #expect(choices.zoom(for: "a.com", privately: true) == 1)
    }
}
