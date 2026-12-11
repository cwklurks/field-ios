import Foundation
import Testing
import UIKit
import WebKit
@testable import Field

/// The long-press menu: Field's own ways to open, copy and share a web
/// link, over what WebKit suggests; a picture's actions stay WebKit's.
@MainActor struct LinkMenuTests {
    func action(_ id: String) -> UIAction {
        UIAction(title: id, identifier: UIAction.Identifier(id)) { _ in }
    }

    func ids(_ elements: [UIMenuElement]) -> [String] {
        elements.flatMap { element -> [String] in
            if let menu = element as? UIMenu { return ids(menu.children) }
            return [(element as? UIAction)?.identifier.rawValue ?? "?"]
        }
    }

    func titles(_ elements: [UIMenuElement]) -> [String] {
        elements.flatMap { element -> [String] in
            if let menu = element as? UIMenu { return titles(menu.children) }
            return [(element as? UIAction)?.title ?? "?"]
        }
    }

    func menu(for link: String?, _ suggested: [UIMenuElement]) -> [UIMenuElement] {
        LinkMenu.menu(for: link.flatMap(URL.init(string:)), from: suggested,
                      newTab: { _ in }, background: { _ in }, share: { _ in })
    }

    let ours = [LinkMenu.newTab, LinkMenu.background, LinkMenu.readLater, LinkMenu.copyLink, LinkMenu.share].map(\.rawValue)

    /// A link: Field's five first; WebKit's open, its new window (which
    /// Field refuses), its copy and share (tracking left in) and its Add to
    /// Reading List (Safari's) go.
    @Test func aLinkGetsFieldsOwn() {
        let menu = menu(for: "https://example.com/a?utm_source=x", [
            action("WKElementActionTypeOpen"),
            action("WKElementActionTypeOpenInNewWindow"),
            action("WKElementActionTypeAddToReadingList"),
            action("WKElementActionTypeCopy"),
            action("WKElementActionTypeShare"),
        ])
        #expect(ids(menu) == ours)
        #expect(titles(menu) == ["Open in New Tab", "Open in Background", "Read Later", "Copy Link", "Share…"])
    }

    /// A picture in a link keeps WebKit's Save to Photos and Copy (the picture).
    @Test func anImageLinkKeepsThePictures() {
        let menu = menu(for: "https://example.com/a", [
            action("WKElementActionTypeOpen"),
            action("WKElementActionTypeOpenInNewTab"),
            UIMenu(title: "", options: .displayInline, children: [
                action("WKElementActionTypeCopy"),
                action("WKElementActionTypeSaveImage"),
            ]),
            action("WKElementActionTypeShare"),
        ])
        #expect(ids(menu) == ours + ["WKElementActionTypeCopy", "WKElementActionTypeSaveImage"])
    }

    /// A picture alone, with no link: all WebKit's.
    @Test func anImageIsWebKits() {
        let suggested = [action("WKElementActionTypeSaveImage"), action("WKElementActionTypeCopy"), action("WKElementActionTypeShare")]
        #expect(ids(menu(for: nil, suggested)) == ids(suggested))
    }

    /// Mail, a phone number: WebKit's, less a new window.
    @Test func otherSchemesKeepWebKits() {
        let suggested = [action("WKElementActionTypeOpen"), action("WKElementActionTypeOpenInNewWindow"), action("WKElementActionTypeCopy")]
        #expect(ids(menu(for: "mailto:a@b.c", suggested)) == ["WKElementActionTypeOpen", "WKElementActionTypeCopy"])
        #expect(ids(menu(for: "tel:+15551234", suggested)) == ["WKElementActionTypeOpen", "WKElementActionTypeCopy"])
    }

    @Test func onlyWebPagesOpenInATab() {
        #expect(LinkMenu.opens(URL(string: "https://example.com")) != nil)
        #expect(LinkMenu.opens(URL(string: "HTTP://example.com")) != nil)
        #expect(LinkMenu.opens(URL(string: "mailto:a@b.c")) == nil)
        #expect(LinkMenu.opens(URL(string: "javascript:void(0)")) == nil)
        #expect(LinkMenu.opens(nil) == nil)
    }

    /// An everyday tab answers the menu itself, and the preview's tap.
    @Test func everydayTabsAnswerTheMenu() {
        let tab = Tab(history: HistoryStore(directory: URL(filePath: "/dev/null"), seed: 0))
        #expect(tab.responds(to: #selector(WKUIDelegate.webView(_:contextMenuConfigurationForElement:completionHandler:))))
        #expect(tab.responds(to: #selector(WKUIDelegate.webView(_:contextMenuForElement:willCommitWithAnimator:))))
    }

    /// Private's: a new private tab first, and no new window.
    @Test func privateOpensInANewPrivateTab() {
        let suggested: [UIMenuElement] = [
            action("WKElementActionTypeOpen"),
            action("WKElementActionTypeOpenInNewWindow"),
            action("WKElementActionTypeCopy"),
        ]
        let menu = PrivateWeb.menu(from: suggested, link: URL(string: "https://example.com"), openTab: { _ in }) {}
        #expect(ids(menu) == [PrivateWeb.newTab.rawValue, "WKElementActionTypeOpen", "WKElementActionTypeCopy"])
        #expect(titles(menu).first == "Open in New Private Tab")
        let mail = PrivateWeb.menu(from: suggested, link: URL(string: "mailto:a@b.c"), openTab: { _ in }) {}
        #expect(ids(mail) == ["WKElementActionTypeOpen", "WKElementActionTypeCopy"])
    }
}
