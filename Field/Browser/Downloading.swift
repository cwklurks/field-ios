// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import WebKit

/// The tab's part in a download: saying which loads are files to keep, and
/// handing each one to Downloads. A link with a `download` attribute is
/// sent the same way from the tab's policy for actions (Tab.swift).
extension Tab {
    /// A response the site marked as a file to keep, or of a type WebKit
    /// can't show, is downloaded. Left to itself WebKit drops the second
    /// kind without a word.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")
        guard FileDownload.wanted(canShow: response.canShowMIMEType, disposition: disposition) else {
            // A PDF to show is fetched as a file too, for Field's reader (TabPDF).
            guard pdf.reads(response) else { return decisionHandler(.allow) }
            Downloads.shared.turning(self)
            return decisionHandler(.download)
        }
        // WebKit goes on to fail the load the page was, sometimes before it
        // says there's a download: noted now, so the tab knows that failure
        // is no trouble (Trouble).
        if response.isForMainFrame { Downloads.shared.turning(self) }
        decisionHandler(.download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        Downloads.shared.begin(download, from: self)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        if pdf.takes(download) { return }
        Downloads.shared.begin(download, from: self)
    }

    /// Its page is in front of the person now: awake, in a window, and not
    /// off to the side of the strip Private shares with the everyday tabs.
    var onScreen: Bool {
        guard let web, let window = web.window else { return false }
        return window.bounds.intersects(web.convert(web.bounds, to: window))
    }
}
