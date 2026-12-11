import Foundation
import Testing
import UIKit
@testable import Field

/// The screenshot editor only offers "Full Page" when the scene's delegate
/// answers UIKit's own selector, so that's checked by name.
@MainActor struct CaptureServiceTests {
    @Test func answersTheSelectorTheScreenshotServiceCalls() {
        let capture = Capture(page: { nil }, announce: { _ in })
        let asked = NSSelectorFromString("screenshotService:generatePDFRepresentationWithCompletion:")
        #expect(capture.responds(to: asked))
    }
}
