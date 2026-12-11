import UIKit
import WebKit

/// What a page asks of you: its alert, confirm and prompt, and a site's
/// sign-in (HTTP authentication), each as an iOS alert over the page.
/// WebKit waits on every one of them, so each is answered exactly once,
/// whatever happens to the alert or the tab.
enum PagePrompts {
    /// One question, as it's shown.
    struct Dialog: Equatable {
        enum Kind: Equatable {
            case alert, confirm, signIn
            /// With the text the field starts with.
            case prompt(String)
        }

        var kind: Kind
        var title: String
        var message: String
        /// The page has asked often enough to be offered a way to stop it.
        var offersStop = false
    }

    enum Answer: Equatable {
        /// OK, with what was typed for a prompt.
        case ok(String? = nil)
        case signIn(user: String, password: String)
        case cancel
        /// No more dialogs from this page.
        case stop
    }

    /// Puts a dialog over a web view and answers once; false when it can't
    /// be shown, and then it never answers. Tests put in their own.
    typealias Presenter = @MainActor (Dialog, WKWebView, @escaping (Answer) -> Void) -> Bool
    static var presenter: Presenter = PageAlerts.present

    /// Who's asking: the frame's own site, so a frame from elsewhere can't
    /// speak as the page around it.
    static func title(host: String) -> String {
        host.isEmpty ? "This page says" : "\(host) says"
    }

    /// The sign-ins Field asks for. Everything else, the server's
    /// certificate and client certificates above all, is WebKit's as before.
    static func asks(method: String, proxy: Bool) -> Bool {
        guard !proxy else { return false }
        return [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodNTLM]
            .contains(method)
    }

    static func signIn(host: String, insecure: Bool, failed: Bool) -> Dialog {
        let connection = insecure
            ? "This connection isn't private, so your password can be read on the way."
            : "Your password goes over a private connection."
        return Dialog(kind: .signIn, title: "Sign in to \(host)",
                      message: failed ? "Those details didn't work. \(connection)" : connection)
    }

    // MARK: - too many

    /// How many dialogs a page shows before each offers a way to stop them.
    static let patience = 2

    /// A page's dialogs so far, until it's replaced by another.
    struct Count: Equatable {
        private(set) var shown = 0
        private(set) var stopped = false

        /// Whether the next one offers a stop, or nil when it's not shown at all.
        mutating func next() -> Bool? {
            guard !stopped else { return nil }
            shown += 1
            return shown > PagePrompts.patience
        }

        mutating func stop() { stopped = true }
    }

    private final class Box { var count = Count() }
    private static let counts = NSMapTable<WKWebView, Box>.weakToStrongObjects()

    fileprivate static func update(_ web: WKWebView, _ change: (inout Count) -> Bool?) -> Bool? {
        let box = counts.object(forKey: web) ?? Box()
        counts.setObject(box, forKey: web)
        return change(&box.count)
    }

    /// A new page has committed: it starts with none.
    static func committed(_ web: WKWebView) {
        counts.removeObject(forKey: web)
    }

    /// Answers once. If it's let go unanswered, an alert taken away without a
    /// tap, it answers Cancel then, so WebKit never waits for ever.
    final class Once {
        private var answer: ((Answer) -> Void)?

        init(_ answer: @escaping (Answer) -> Void) {
            self.answer = answer
        }

        func callAsFunction(_ given: Answer) {
            guard let answer else { return }
            self.answer = nil
            answer(given)
        }

        /// Answered some other way.
        func disarm() { answer = nil }

        isolated deinit {
            answer?(.cancel)
        }
    }
}

extension Tab {
    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor () -> Void
    ) {
        ask(.alert, message, frame, webView) { _ in completionHandler() }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        ask(.confirm, message, frame, webView) { answer in
            if case .ok = answer { completionHandler(true) } else { completionHandler(false) }
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor (String?) -> Void
    ) {
        ask(.prompt(defaultText ?? ""), prompt, frame, webView) { answer in
            if case .ok(let text) = answer { completionHandler(text ?? "") } else { completionHandler(nil) }
        }
    }

    /// A dialog from a tab that isn't on screen is answered Cancel at once,
    /// rather than shown over the tab you're looking at: there's no telling
    /// when you'd come back to it, and the page waits until then.
    private func ask(
        _ kind: PagePrompts.Dialog.Kind,
        _ message: String,
        _ frame: WKFrameInfo,
        _ web: WKWebView,
        _ answer: @escaping (PagePrompts.Answer) -> Void
    ) {
        // Quiet answers Cancel for you, as for a hidden tab.
        guard visible, !quiet.isOn(for: url, in: space),
              let offersStop = PagePrompts.update(web, { $0.next() }) else { return answer(.cancel) }
        let dialog = PagePrompts.Dialog(kind: kind, title: PagePrompts.title(host: frame.securityOrigin.host),
                                        message: message, offersStop: offersStop)
        let once = PagePrompts.Once { [weak web] given in
            if given == .stop, let web { _ = PagePrompts.update(web) { $0.stop(); return nil } }
            answer(given)
        }
        guard PagePrompts.presenter(dialog, web, once.callAsFunction) else {
            once.disarm()
            return answer(.cancel)
        }
    }

    /// A site's own sign-in. Kept for the session only, never on disk, and
    /// a private tab's goes with its store.
    func webView(
        _ webView: WKWebView,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        guard visible, PagePrompts.asks(method: space.authenticationMethod, proxy: space.isProxy()) else {
            return completionHandler(.performDefaultHandling, nil)
        }
        let dialog = PagePrompts.signIn(host: space.host, insecure: space.protocol?.lowercased() == "http",
                                        failed: challenge.previousFailureCount > 0)
        let once = PagePrompts.Once { answer in
            guard case .signIn(let user, let password) = answer else {
                return completionHandler(.cancelAuthenticationChallenge, nil)
            }
            completionHandler(.useCredential, URLCredential(user: user, password: password, persistence: .forSession))
        }
        guard PagePrompts.presenter(dialog, webView, once.callAsFunction) else {
            once.disarm()
            return completionHandler(.performDefaultHandling, nil)
        }
    }
}
