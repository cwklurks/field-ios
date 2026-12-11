// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import SwiftUI
import UIKit

/// Focus's two sheets, put up from UIKit as Saved's are (SavedSheets): the
/// one that starts a session, and the report of how one went. Each is as
/// tall as what it holds and no taller, so a short summary doesn't sit at
/// the top of an empty sheet.
@MainActor
enum FocusSheets {
    /// The goal and the length, from the address's long press.
    static func showStart(_ browser: Browser) {
        guard let top else { return }
        let host = Host(rootView: AnyView(EmptyView()))
        let view = { [weak host] in
            FocusStart(focus: browser.focus, onDone: { host?.dismiss(animated: true) }, onLast: {
                // One sheet at a time: the report comes up as this one lands.
                host?.dismiss(animated: true) { showReport(browser) }
            })
        }
        host.rootView = AnyView(view().rooted())
        present(host, from: top, height: height(of: view(), in: top))
    }

    /// How the session is going, or how the last one went. Nothing to show
    /// is nothing put up.
    static func showReport(_ browser: Browser) {
        guard browser.focus.report != nil, let top else { return }
        let host = Host(rootView: AnyView(EmptyView()))
        let view = { [weak host] (scrolls: Bool) in
            FocusReport(focus: browser.focus, saved: browser.saved, onOpen: { url in
                // The sheet goes and the page starts in the same moment.
                host?.dismiss(animated: true)
                if browser.privately { browser.leavePrivate() }
                browser.hideTabs()
                browser.go(to: url)
            }, onDone: { host?.dismiss(animated: true) }, onForget: {
                host?.dismiss(animated: true) { browser.focus.forget() }
            }, scrolls: scrolls)
        }
        host.rootView = AnyView(view(true).rooted())
        present(host, from: top, height: height(of: view(false), in: top))
    }

    // MARK: - hosts

    private static func present(_ host: Host, from top: UIViewController, height: CGFloat) {
        host.view.backgroundColor = Palette.UI.ground
        if let sheet = host.sheetPresentationController {
            // What it holds, up to the tallest a sheet goes; past that it scrolls.
            sheet.detents = [.custom(identifier: .init("focus")) { context in min(height, context.maximumDetentValue) }]
            sheet.prefersGrabberVisible = false
        }
        top.present(host, animated: true)
    }

    /// How tall `view` wants to be at the window's width, laid out once
    /// off screen with the type size the app is showing.
    private static func height(of view: some View, in top: UIViewController) -> CGFloat {
        let width = top.view.window?.bounds.width ?? top.view.bounds.width
        let measure = UIHostingController(rootView: view.rooted().fixedSize(horizontal: false, vertical: true))
        measure.overrideUserInterfaceStyle = top.traitCollection.userInterfaceStyle
        measure.traitOverrides.preferredContentSizeCategory = top.traitCollection.preferredContentSizeCategory
        return ceil(measure.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }

    private static var top: UIViewController? {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    final class Host: UIHostingController<AnyView> {}
}

private extension View {
    /// What a sheet would take from the app's root, which one UIKit puts up
    /// doesn't.
    func rooted() -> some View {
        tint(Palette.ink).dynamicTypeSize(...Ramp.cap)
    }
}
