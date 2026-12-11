// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import Foundation
import WebKit

/// The tab's part in reading a saved page's copy: when one is shown in
/// place of the site, and how.
extension Tab {
    /// Before a load. A saved PDF opens from its file whatever the
    /// connection, since a PDF doesn't change. A saved page opens from its
    /// copy when it was asked for (Saved's "Open Offline Copy"), or when
    /// the phone has no network at all.
    func showsCopy(for request: URLRequest, in web: WKWebView) -> Bool {
        guard let url = request.url, let kept = Offline.shared.copy(for: url) else { return false }
        let asked = Offline.shared.took(kept.page.id)
        guard asked || kept.copy.kind == .pdf || !Offline.shared.reachable else { return false }
        show(kept, in: web)
        if !asked, kept.copy.kind != .pdf { announce(TabCopy.said) }
        return true
    }

    /// After a load failed for want of a way to the site.
    func showsCopy(after error: Error) -> Bool {
        let error = error as NSError
        guard error.domain == NSURLErrorDomain, TabCopy.unreachable.contains(error.code), let web,
              let url = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL ?? url,
              let kept = Offline.shared.copy(for: url), TabCopy.mayShow(kept.page.id) else { return false }
        show(kept, in: web)
        announce(TabCopy.said)
        return true
    }

    /// A PDF's copy goes to the reader, which finds the file itself. A
    /// page's is loaded at the page's own address, so the bar, Saved and a
    /// reload all know it for that page.
    private func show(_ kept: Offline.Kept, in web: WKWebView) {
        showingCopy(page: kept.copy.kind != .pdf)
        if kept.copy.kind == .pdf, let inner = PDFAddress.inner(for: kept.page.url) {
            web.load(URLRequest(url: inner))
            return
        }
        let (file, kind, url) = (kept.file, kept.copy.kind, kept.page.url)
        Task { [weak web] in
            let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: file) }.value
            guard let web, let data else { return }
            let type = kind == .page ? "application/x-webarchive" : "text/html"
            web.load(data, mimeType: type, characterEncodingName: "utf-8", baseURL: url)
        }
    }
}

@MainActor enum TabCopy {
    static let said = "No connection, so here's your offline copy."
    /// The bar's note while one is shown.
    static let note = "Offline copy"

    /// The failures that mean the site couldn't be reached, not that it
    /// said no.
    static let unreachable: Set<Int> = [
        NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost,
        NSURLErrorDNSLookupFailed, NSURLErrorCannotConnectToHost, NSURLErrorTimedOut,
        NSURLErrorInternationalRoamingOff, NSURLErrorDataNotAllowed, NSURLErrorCallIsActive,
    ]

    private static var last: (id: UUID, at: ContinuousClock.Instant)?

    /// Not twice running: a copy that itself fails to show is a failure,
    /// said as one, never a loop.
    static func mayShow(_ id: UUID) -> Bool {
        if let last, last.id == id, ContinuousClock.now - last.at < .seconds(2) { return false }
        last = (id, .now)
        return true
    }
}
