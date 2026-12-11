import FieldKit
import UIKit
import WebKit

/// The spot a page is scrolled to: the words on screen, read by Field's
/// own script (SpotScript), and the link FieldKit's Spot makes of them.
/// Nothing is fetched and nothing leaves the page's process but its text.
enum PageSpot {
    /// The words on screen in `web`, or nil when there are none: a picture,
    /// a map, a page that hasn't drawn.
    static func seen(in web: WKWebView) async -> TextDirective? {
        let band = band(of: web)
        guard let found = try? await web.callAsyncJavaScript(SpotScript.read, arguments: band, contentWorld: Tab.world),
              let page = found as? [String: Any],
              let blocks = page["blocks"] as? [String],
              let first = page["first"] as? [Int], first.count == 2,
              let last = page["last"] as? [Int], last.count == 2 else { return nil }
        let reading = Spot.Reading(blocks: blocks, first: .init(block: first[0], word: first[1]),
                                   last: .init(block: last[0], word: last[1]))
        return Spot.directive(for: reading)
    }

    /// The part of the document on screen, in the page's own points.
    private static func band(of web: WKWebView) -> [String: Any] {
        let scroll = web.scrollView
        let zoom = max(scroll.zoomScale, 0.01)
        // What the status bar and the bar cover isn't on screen.
        let above = max(scroll.adjustedContentInset.top, web.obscuredContentInsets.top)
        let below = max(scroll.adjustedContentInset.bottom, web.obscuredContentInsets.bottom)
        return [
            "top": (scroll.contentOffset.y + above) / zoom,
            "bottom": (scroll.contentOffset.y + scroll.bounds.height - below) / zoom,
        ]
    }

    /// A link to what's on screen: the page's address, without its tracking
    /// parameters, and the words.
    static func link(to web: WKWebView, at page: URL) async -> URL? {
        await seen(in: web)?.link(on: Guarded.stripped(page))
    }

    /// Scrolls `web` to the words and marks them for a moment. False when
    /// the page no longer has them.
    @discardableResult
    static func show(_ directive: TextDirective, in web: WKWebView) async -> Bool {
        let found = try? await web.callAsyncJavaScript(
            SpotScript.show, arguments: ["directive": terms(of: directive)], contentWorld: Tab.world)
        return (found as? Bool) == true
    }

    /// Whether the first of the words is on screen now. Nil when the page
    /// no longer has them.
    static func shows(_ directive: TextDirective, in web: WKWebView) async -> Bool? {
        var arguments = band(of: web)
        arguments["directive"] = terms(of: directive)
        let found = try? await web.callAsyncJavaScript(SpotScript.shown, arguments: arguments, contentWorld: Tab.world)
        return found as? Bool
    }

    private static func terms(of directive: TextDirective) -> [String: Any] {
        [
            "prefix": directive.prefix ?? NSNull(), "start": directive.start,
            "end": directive.end ?? NSNull(), "suffix": directive.suffix ?? NSNull(),
        ]
    }
}
