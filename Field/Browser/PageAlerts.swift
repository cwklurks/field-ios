import UIKit
import WebKit

/// PagePrompts' dialogs as alerts, over whatever is on top of the page's
/// window. One at a time: while something else is already asking, the new
/// one isn't shown.
enum PageAlerts {
    static func present(_ dialog: PagePrompts.Dialog, over web: WKWebView, answer: @escaping (PagePrompts.Answer) -> Void) -> Bool {
        guard var top = web.window?.rootViewController else { return false }
        while let next = top.presentedViewController { top = next }
        guard !(top is UIAlertController), !top.isBeingDismissed else { return false }

        let alert = UIAlertController(title: dialog.title, message: dialog.message, preferredStyle: .alert)
        // The page's web view leaving the window (its tab put to sleep or
        // closed under the alert) takes the alert with it, answered Cancel.
        // Only the alert's buttons hold the answer, so an alert taken away
        // some other way lets it go, and it answers then (Once).
        let held = Held(answer)
        let leaving = Leaving()
        leaving.gone = { [weak alert, weak held] in
            held?.answer(.cancel)
            alert?.dismiss(animated: false)
        }
        web.addSubview(leaving)
        let reply: (PagePrompts.Answer) -> Void = { given in
            leaving.disarm()
            held.answer(given)
        }

        switch dialog.kind {
        case .alert:
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in reply(.ok()) })
        case .confirm:
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in reply(.cancel) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in reply(.ok()) })
        case .prompt(let text):
            alert.addTextField { $0.text = text }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in reply(.cancel) })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
                reply(.ok(alert?.textFields?.first?.text ?? ""))
            })
        case .signIn:
            alert.addTextField {
                $0.placeholder = "Username"
                $0.textContentType = .username
                $0.autocapitalizationType = .none
                $0.autocorrectionType = .no
            }
            alert.addTextField {
                $0.placeholder = "Password"
                $0.textContentType = .password
                $0.isSecureTextEntry = true
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in reply(.cancel) })
            alert.addAction(UIAlertAction(title: "Sign In", style: .default) { [weak alert] _ in
                let fields = alert?.textFields ?? []
                reply(.signIn(user: fields.first?.text ?? "", password: fields.last?.text ?? ""))
            })
        }
        alert.preferredAction = alert.actions.last
        if dialog.offersStop {
            alert.addAction(UIAlertAction(title: "Stop This Page's Dialogs", style: .destructive) { _ in reply(.stop) })
        }
        top.present(alert, animated: true)
        return true
    }

    private final class Held {
        let answer: (PagePrompts.Answer) -> Void
        init(_ answer: @escaping (PagePrompts.Answer) -> Void) { self.answer = answer }
    }

    /// An empty view riding on the web view, to hear when it leaves the window.
    private final class Leaving: UIView {
        var gone: (() -> Void)?

        init() {
            super.init(frame: .zero)
            isHidden = true
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window == nil, let gone else { return }
            disarm()
            gone()
        }

        func disarm() {
            gone = nil
            removeFromSuperview()
        }
    }
}
