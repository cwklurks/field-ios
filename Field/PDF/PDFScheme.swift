// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import WebKit

/// The page a PDF is read over: nothing but the reader's ground and the
/// PDF's name, at the reader's own address (FieldKit's PDFAddress). The web
/// view commits it like any page, so the tab's back and forward, its sleep
/// and its session hold the PDF with nothing of their own to remember, and
/// the reader sits on top of it (TabPDF).
final class PDFScheme: NSObject, WKURLSchemeHandler {
    static let shared = PDFScheme()

    /// On a configuration that hasn't got it. One WebKit made for a window
    /// has its opener's, and a second handler for a scheme throws.
    static func register(on config: WKWebViewConfiguration) {
        guard config.urlSchemeHandler(forURLScheme: PDFAddress.scheme) == nil else { return }
        config.setURLSchemeHandler(shared, forURLScheme: PDFAddress.scheme)
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, let real = PDFAddress.real(url) else {
            return task.didFailWithError(URLError(.badURL))
        }
        let body = Data(PDFScheme.page(named: PDFAddress.name(for: real)).utf8)
        task.didReceive(URLResponse(url: url, mimeType: "text/html", expectedContentLength: body.count, textEncodingName: "utf-8"))
        task.didReceive(body)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

    /// The name is the address's, so whoever wrote the address wrote it.
    static func page(named name: String) -> String {
        let safe = name
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        return """
        <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">
        <meta name="color-scheme" content="light dark"><title>\(safe)</title>
        <style>html{background:\(PDFLook.css(dark: false))}@media(prefers-color-scheme:dark){html{background:\(PDFLook.css(dark: true))}}</style>
        """
    }
}

/// What the reader's pages lie on: a step off the app's ground either way,
/// so a white page has an edge in light and stands clear in dark.
nonisolated enum PDFLook {
    static let light: CGFloat = 0.945
    static let dark: CGFloat = 0.07

    static let ground = UIColor { traits in
        UIColor(white: traits.userInterfaceStyle == .dark ? dark : light, alpha: 1)
    }

    static func css(dark: Bool) -> String {
        let level = Int(((dark ? self.dark : light) * 255).rounded())
        return "rgb(\(level),\(level),\(level))"
    }
}
