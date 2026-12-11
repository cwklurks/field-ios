// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import WebKit

/// Quiet on a tab's page: autoplay held, the camera and microphone turned
/// down. The cookie-banner list is ContentBlocking's (`apply`, `setQuiet`);
/// dialogs and popup toasts are held where they're asked for (PagePrompts,
/// Tab's `popupBlocked`).
extension Tab {
    /// While the web view is made. WebKit reads the autoplay rule only now,
    /// and then holds everything that starts without a tap itself. A tab
    /// made while Quiet was off has the script do it instead.
    func prepareQuiet(_ config: WKWebViewConfiguration) {
        if quiet.holdsAutoplay(in: space) { config.mediaTypesRequiringUserActionForPlayback = .all }
        let relay = QuietRelay()
        relay.tab = self
        config.userContentController.addScriptMessageHandler(relay, contentWorld: Tab.world, name: QuietRelay.name)
        config.userContentController.addUserScript(
            WKUserScript(source: QuietRelay.script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Tab.world)
        )
        quiet.watch(self)
    }

    /// Whether the script pauses what starts by itself: only where WebKit
    /// doesn't already, so nothing a tap started is ever stopped by mistake.
    /// WebKit lets muted sound start by itself either way; it's silent.
    fileprivate func scriptHolds(_ web: WKWebView) -> Bool {
        quiet.holdsAutoplay(for: web.url, in: space) && web.configuration.mediaTypesRequiringUserActionForPlayback != .all
    }

    /// Quiet changed: the page there now follows. Autoplay is held or let go
    /// at once. The cookie list only reaches the next page, so the banners
    /// of the big consent tools are hidden on this one now, by name.
    func quietChanged() {
        guard let web else { return }
        let on = quiet.isOn(for: url, in: space)
        ContentBlocking.shared.setQuiet(on, on: web.configuration.userContentController)
        web.evaluateJavaScript("window.fieldQuiet && fieldQuiet(\(scriptHolds(web)), \(on))", in: nil, in: Tab.world) { _ in }
    }

    /// The camera and microphone: turned down without a word while Quiet is
    /// on, and otherwise WebKit's own question, as before.
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        decisionHandler(quiet.isOn(for: webView.url, in: space) ? .deny : .prompt)
    }
}

/// Tells each frame's script, as it starts, whether to hold what plays by
/// itself: by the tab's page, not the frame's, so an embed can't opt out.
private final class QuietRelay: NSObject, WKScriptMessageHandlerWithReply {
    static let name = "fieldQuiet"

    /// The containers of the consent tools most sites use, and the classes
    /// they put on the page to stop it scrolling. Only for a page that was
    /// already open when Quiet came on: from the next, the list does it.
    static let banners = """
    #onetrust-consent-sdk, #CybotCookiebotDialog, #CybotCookiebotDialogBodyUnderlay, #didomi-host,
    #qc-cmp2-container, div[id^="sp_message_container_"], #usercentrics-root, #truste-consent-track,
    .truste_box_overlay, .cky-consent-container, .cky-overlay, .osano-cm-window, #cmplz-cookiebanner-container,
    #iubenda-cs-banner, .fc-consent-root, #cookiescript_injected { display: none !important; }
    html.sp-message-open, body.didomi-popup-open, body.qc-cmp-ui-showing, body.cky-modal-open {
        overflow: auto !important; position: static !important;
    }
    """

    /// Media a tap started may play on; anything else that starts is paused
    /// while `hold` is on. `play` doesn't bubble, so it's caught on the way
    /// down. A tap counts while the page's user activation does.
    static let script = """
    (() => {
        let hold = false;
        const tapped = new WeakSet();
        const active = () => !!(navigator.userActivation && navigator.userActivation.isActive);
        const pause = (media) => { if (hold && !tapped.has(media) && !media.paused) media.pause(); };
        document.addEventListener("play", (event) => {
            const media = event.target;
            if (!(media instanceof HTMLMediaElement)) return;
            if (active()) tapped.add(media); else pause(media);
        }, true);
        let sheet = null;
        window.fieldQuiet = (holding, hiding) => {
            hold = holding;
            if (hold) document.querySelectorAll("video, audio").forEach(pause);
            if (hiding === undefined) return;
            if (hiding && !sheet) {
                sheet = document.createElement("style");
                sheet.textContent = \(banners.debugDescription);
                document.documentElement.appendChild(sheet);
            } else if (!hiding && sheet) {
                sheet.remove();
                sheet = null;
            }
        };
        window.webkit.messageHandlers.\(name).postMessage(null).then((holding) => window.fieldQuiet(holding), () => {});
    })();
    """

    weak var tab: Tab?

    func userContentController(
        _ controller: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor (Any?, String?) -> Void
    ) {
        guard let tab, let web = message.webView, web === tab.web else { return replyHandler(false, nil) }
        replyHandler(tab.scriptHolds(web), nil)
    }
}
