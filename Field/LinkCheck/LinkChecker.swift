// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import WebKit

/// Visits a link before you do, to say what's behind it: a throwaway web
/// view with a store of its own that keeps nothing (no cookies in, none
/// out), Field's blocker on, and its media held. It reads the page a moment
/// after it loads, or at the time limit with whatever has loaded, and is
/// gone when it has. Nothing about the visit is logged.
@MainActor final class LinkChecker: NSObject, WKNavigationDelegate {
    private let url: URL
    private let limit: Duration
    private let settle: Duration
    private let site: (String) -> String
    private var web: WKWebView?
    private var status: Int?
    private var headers: [String: String] = [:]
    private var committed = false
    private var answer: CheckedContinuation<LinkVerdict, Never>?
    private var timer: Task<Void, Never>?
    /// What the page called itself, once read.
    private(set) var title: String?

    /// `prepare` puts the blocker's lists on the check's controller (tests
    /// give their own); `site` tells the page's own requests from others'.
    init(
        _ url: URL,
        limit: Duration = .seconds(6),
        settle: Duration = .milliseconds(600),
        site: @escaping (String) -> String = { ContentBlocking.shared.site($0) },
        prepare: @escaping (WKUserContentController, String?) -> Void = { ContentBlocking.shared.apply(to: $0, host: $1) }
    ) {
        self.url = url
        self.limit = limit
        self.settle = settle
        self.site = site
        super.init()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.applicationNameForUserAgent = Tab.userAgentName
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.userContentController.addUserScript(LinkCheckScript.listen)
        prepare(config.userContentController, url.host())
        // A phone's screen, for what covers how much of it.
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        web.navigationDelegate = self
        self.web = web
    }

    /// The verdict, or "Couldn't check" if the page didn't arrive in time,
    /// failed, or the task was cancelled (the menu closed).
    func run() async -> LinkVerdict {
        guard let web else { return .couldntCheck }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                guard !Task.isCancelled else { return answer.resume(returning: .couldntCheck) }
                self.answer = answer
                web.load(URLRequest(url: url, timeoutInterval: limit.seconds))
                timer = Task { [weak self, limit] in
                    try? await Task.sleep(for: limit)
                    guard !Task.isCancelled, let self else { return }
                    // Still loading: read what's there, if anything is, and
                    // give up if even that doesn't answer soon.
                    if self.committed {
                        Task { await self.read() }
                        try? await Task.sleep(for: .seconds(1.5))
                    }
                    guard !Task.isCancelled else { return }
                    self.finish(.couldntCheck)
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(.couldntCheck) }
        }
    }

    private func read() async {
        guard answer != nil, let web else { return }
        let json = try? await web.evaluateJavaScript(LinkCheckScript.read, contentWorld: Tab.world) as? String
        guard answer != nil else { return }
        guard let json, var facts = try? JSONDecoder().decode(PageFacts.self, from: Data(json.utf8)) else {
            return finish(.couldntCheck)
        }
        facts.requested = url
        facts.status = status
        facts.headers = headers
        title = facts.title.isEmpty ? nil : facts.title
        finish(LinkVerdict(facts, site: site))
    }

    private func finish(_ verdict: LinkVerdict) {
        timer?.cancel()
        timer = nil
        web?.stopLoading()
        web?.navigationDelegate = nil
        web = nil
        answer?.resume(returning: verdict)
        answer = nil
    }

    // MARK: WKNavigationDelegate

    /// Web pages only: a link that heads into an app, or anywhere that isn't
    /// http, stops there.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard ["http", "https"].contains(navigationAction.request.url?.scheme?.lowercased()) else {
            if navigationAction.targetFrame?.isMainFrame == true { finish(.couldntCheck) }
            return .cancel
        }
        return .allow
    }

    /// The main page's status and headers; a file rather than a page isn't
    /// fetched at all.
    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        guard navigationResponse.isForMainFrame else { return .allow }
        if let http = navigationResponse.response as? HTTPURLResponse {
            status = http.statusCode
            headers = Dictionary(http.allHeaderFields.compactMap { key, value in
                (key as? String).map { ($0.lowercased(), "\(value)") }
            }, uniquingKeysWith: { first, _ in first })
        }
        guard navigationResponse.canShowMIMEType else {
            finish(.couldntCheck)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        committed = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { [weak self, settle] in
            // Consent platforms and paywalls arrive a beat after the page.
            try? await Task.sleep(for: settle)
            await self?.read()
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard !Self.interrupted(error) else { return }
        finish(.couldntCheck)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard !Self.interrupted(error) else { return }
        // Committed, then failed partway: what arrived can still be read.
        Task { await read() }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        finish(.couldntCheck)
    }

    /// A redirect by script, or the check's own stop: not a failure.
    private static func interrupted(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled
    }
}

private extension Duration {
    var seconds: TimeInterval {
        let (s, atto) = components
        return TimeInterval(s) + TimeInterval(atto) / 1e18
    }
}
