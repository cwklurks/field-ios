// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import SwiftUI
import UIKit
import WebKit

/// The long-press menu in an everyday tab. A link to a web page gets
/// Field's own: open it in a new tab (and go to it, as Safari does unless
/// you've asked for background tabs), or in one behind this, keep it for
/// later in Saved, copy it or share it, without its tracking. WebKit's own
/// ways to open it go, since its new window is one Field refuses, and so
/// does its Add to Reading List, which is Safari's. Its preview says what's
/// behind the link (LinkCheck). A picture keeps WebKit's actions, and any
/// other link (mail, a phone number) keeps WebKit's menu.
enum LinkMenu {
    static let newTab = UIAction.Identifier("field.link.newTab")
    static let background = UIAction.Identifier("field.link.background")
    static let readLater = UIAction.Identifier("field.link.readLater")
    static let copyLink = UIAction.Identifier("field.link.copy")
    static let check = UIAction.Identifier("field.link.check")
    static let share = UIAction.Identifier("field.link.share")

    /// The link, if it's one Field opens in a tab: a web page's.
    static func opens(_ url: URL?) -> URL? {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }

    static func menu(
        for link: URL?,
        from suggested: [UIMenuElement],
        newTab: @escaping (URL) -> Void,
        background: @escaping (URL) -> Void,
        readLater: @escaping (URL) -> Void = { _ in },
        share: @escaping (URL) -> Void,
        check: LinkCheck? = nil
    ) -> [UIMenuElement] {
        let picture = shows(picture: suggested)
        guard let link = opens(link) else { return webKits(suggested, overLink: false, picture: picture) }
        let opening = UIMenu(options: .displayInline, children: [
            UIAction(title: "Open in New Tab", image: UIImage(systemName: "plus.square.on.square"), identifier: self.newTab) { _ in
                newTab(link)
            },
            UIAction(title: "Open in Background", image: UIImage(systemName: "square.on.square"), identifier: self.background) { _ in
                background(link)
            },
        ])
        let passing = UIMenu(options: .displayInline, children: [
            UIAction(title: "Read Later", image: UIImage(systemName: "eyeglasses"), identifier: self.readLater) { _ in
                readLater(Guarded.stripped(link))
            },
            UIAction(title: "Copy Link", image: UIImage(systemName: "link"), identifier: copyLink) { _ in Guarded.copy(link) },
            UIAction(title: "Share…", image: UIImage(systemName: "square.and.arrow.up"), identifier: self.share) { _ in
                share(Guarded.stripped(link))
            },
        ])
        // Saving power, the check waits to be asked, and the menu stays up
        // to show its answer in the preview. Near the top, where a tall
        // preview can't push it out of sight.
        let checking: [UIMenuElement] = check.flatMap { check in
            guard !check.automatic else { return nil }
            return [UIMenu(options: .displayInline, children: [
                UIAction(title: "Check Link", image: UIImage(systemName: "checkmark.shield"), identifier: self.check,
                         attributes: .keepsMenuPresented) { _ in check.ask() },
            ])]
        } ?? []
        return [opening] + checking + [passing] + webKits(suggested, overLink: true, picture: picture)
    }

    /// What's left of WebKit's: never its new window or tab, which Field
    /// refuses. Over a web link, nor its Open, Share, Add to Reading List
    /// (Safari's, not Field's) or (unless it's a picture's) Copy, which
    /// Field's own stand in for.
    private static func webKits(_ suggested: [UIMenuElement], overLink: Bool, picture: Bool) -> [UIMenuElement] {
        suggested.compactMap { element in
            if let menu = element as? UIMenu {
                let children = webKits(menu.children, overLink: overLink, picture: picture)
                return children.isEmpty ? nil : menu.replacingChildren(children)
            }
            guard let action = element as? UIAction else { return element }
            let id = action.identifier.rawValue
            if id.hasPrefix("WKElementActionTypeOpenInNewWindow") || id.hasPrefix("WKElementActionTypeOpenInNewTab") { return nil }
            guard overLink else { return action }
            if id == "WKElementActionTypeOpen" || id.hasPrefix("WKElementActionTypeShare")
                || id.hasPrefix("WKElementActionTypeAddToReadingList") { return nil }
            if !picture, id.hasPrefix("WKElementActionTypeCopy") { return nil }
            return action
        }
    }

    /// WebKit offers Save to Photos only for a picture.
    private static func shows(picture elements: [UIMenuElement]) -> Bool {
        elements.contains { element in
            if let menu = element as? UIMenu { return shows(picture: menu.children) }
            return (element as? UIAction)?.identifier.rawValue.hasPrefix("WKElementActionTypeSaveImage") == true
        }
    }
}

extension Tab {
    /// A private tab never gets here: PrivateUIDelegate answers for it.
    func webView(
        _ webView: WKWebView,
        contextMenuConfigurationForElement elementInfo: WKContextMenuElementInfo,
        completionHandler: @escaping @MainActor (UIContextMenuConfiguration?) -> Void
    ) {
        let link = LinkMenu.opens(elementInfo.linkURL)
        let check = link.map { LinkCheck($0) }
        let preview: UIContextMenuContentPreviewProvider? = link.map { url in { LinkPreview(url, check: check) } }
        completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: preview) { [weak self, weak webView] suggested in
            UIMenu(children: LinkMenu.menu(
                for: elementInfo.linkURL, from: suggested,
                newTab: { self?.openTab($0) },
                background: { self?.openBehind($0) },
                readLater: { url in self?.readLater(url, check?.title ?? url.host() ?? url.absoluteString) },
                share: { url in
                    guard let webView else { return }
                    LinkMenu.present(UIActivityViewController(activityItems: [url], applicationActivities: nil), from: webView)
                },
                check: check
            ))
        })
    }

    /// The preview, tapped: the link opens here, as a tap on it would.
    func webView(
        _ webView: WKWebView,
        contextMenuForElement elementInfo: WKContextMenuElementInfo,
        willCommitWithAnimator animator: any UIContextMenuInteractionCommitAnimating
    ) {
        guard let url = LinkMenu.opens(elementInfo.linkURL) else { return }
        animator.addCompletion { [weak self] in self?.load(url) }
    }
}

extension LinkMenu {
    /// Over whatever is on top, from the page.
    static func present(_ sheet: UIViewController, from web: WKWebView) {
        guard var top = web.window?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        sheet.popoverPresentationController?.sourceView = web
        top.present(sheet, animated: true)
    }
}

/// The page a link goes to, over the long-press menu: its own web view,
/// with the address stripped and the blocker's lists, as a tab would load it.
/// At its foot, what the link check found.
private final class LinkPreview: UIViewController {
    private let url: URL
    private let check: LinkCheck?

    init(_ url: URL, check: LinkCheck?) {
        self.url = url
        self.check = check
        super.init(nibName: nil, bundle: nil)
    }

    /// On screen: the menu has finished arriving, so the check can't slow it.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        check?.shown()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        check?.cancel()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.applicationNameForUserAgent = Tab.userAgentName
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let url = Guarded.stripped(url)
        let web = WKWebView(frame: .zero, configuration: config)
        web.backgroundColor = Palette.UI.ground
        if let check { view = withVerdict(of: check, under: web) } else { view = web }
        let content = config.userContentController
        ContentBlocking.shared.whenLookedUp {
            ContentBlocking.shared.apply(to: content, host: url.host())
            web.load(URLRequest(url: url))
        }
    }

    /// The page above, the check's strip below it.
    private func withVerdict(of check: LinkCheck, under web: WKWebView) -> UIView {
        let box = UIView()
        box.backgroundColor = Palette.UI.ground
        let strip = UIHostingController(rootView: LinkVerdictStrip(check: check).dynamicTypeSize(...Ramp.cap))
        strip.sizingOptions = .intrinsicContentSize
        strip.view.backgroundColor = .clear
        addChild(strip)
        for part in [web, strip.view!] {
            part.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(part)
        }
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: box.topAnchor),
            web.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: strip.view.topAnchor),
            strip.view.leadingAnchor.constraint(equalTo: box.leadingAnchor),
            strip.view.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            strip.view.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])
        strip.didMove(toParent: self)
        return box
    }
}
