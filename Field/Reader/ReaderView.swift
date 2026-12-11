// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import FieldKit
import UIKit
import WebKit

/// Reader on screen: a sheet over the page with the article set for reading,
/// and a pill at the foot, like the bar, to close it or change how it's set.
///
/// The article is a local document (ReaderPage) in a web view of its own that
/// runs no page script, uses the tab's own data store (Private's, for a
/// private tab) and the tab's blocking. A tapped link closes Reader and goes
/// to it in the tab, so the guard sees it as it would any link.
final class ReaderView: UIViewController {
    private weak var page: Tab?
    private let url: URL
    private let reading: Task<ReaderArticle?, Never>
    private var article: ReaderArticle?
    private var style = ReaderStore.shared.style
    private var colours: ReaderColours { ReaderColours.of(style.theme) }

    private(set) var web: WKWebView!
    private let pill = ReaderPill()
    /// The text softens into the sheet's top edge once it has moved, rather
    /// than being cut at it: the ground, fading to clear.
    private let fade = CAGradientLayer()
    private var pillShown = true
    /// Whether the article has been put on screen.
    private(set) var shown = false
    /// A link was tapped: where to go once Reader has gone.
    private var leavingTo: URL?

    /// Where the pill's Save keeps the page; no Save without one.
    private let saved: SavedStore?

    init(tab: Tab, url: URL, article: Task<ReaderArticle?, Never>, saved: SavedStore? = nil) {
        self.page = tab
        self.url = url
        self.saved = saved
        reading = article
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        sheetPresentationController?.prefersEdgeAttachedInCompactHeight = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "reader"

        let config = WKWebViewConfiguration()
        // The article's own scripts never run; Field's style changes do, from
        // the app, which this doesn't stop.
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.allowsInlineMediaPlayback = false
        config.dataDetectorTypes = []
        if let store = page?.web?.configuration.websiteDataStore { config.websiteDataStore = store }
        ContentBlocking.shared.apply(to: config.userContentController, host: url.host())
        web = WKWebView(frame: view.bounds, configuration: config)
        web.navigationDelegate = self
        web.isOpaque = false
        web.alpha = 0
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.scrollView.delegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.accessibilityIdentifier = "reader.page"
        #if DEBUG
        web.isInspectable = true
        #endif
        view.addSubview(web)

        pill.translatesAutoresizingMaskIntoConstraints = false
        pill.close.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .primaryActionTriggered)
        pill.label.text = ReaderLine.site(name: nil, host: url.host())
        pill.save.isHidden = saved == nil
        pill.save.addAction(UIAction { [weak self] _ in self?.save() }, for: .primaryActionTriggered)
        markSaved()
        pill.style.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.styleItems() ?? [])
        }])
        fade.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: 28)
        fade.opacity = 0
        view.layer.addSublayer(fade)
        view.addSubview(pill)
        // As wide as the bar, up to a width that still reads as a pill.
        let wide = pill.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -2 * Bar.margin)
        wide.priority = .defaultHigh
        NSLayoutConstraint.activate([
            pill.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            wide,
            pill.widthAnchor.constraint(lessThanOrEqualToConstant: 440),
            pill.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -4),
            pill.heightAnchor.constraint(equalToConstant: Bar.height),
        ])
        paint()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in self.restyle() }

        Task { [weak self] in
            guard let self else { return }
            let article = await reading.value
            guard let article else { return fail() }
            self.article = article
            pill.label.text = article.site ?? pill.label.text
            web.loadHTMLString(ReaderPage.html(for: article, style: style, scale: scale), baseURL: nil)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard shown, let tab = page else { return }
        let scroll = web.scrollView
        let length = max(1, scroll.contentSize.height - scroll.bounds.height)
        ReaderStore.shared.keep(min(max(scroll.contentOffset.y / length, 0), 1), in: tab, for: url)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard let leavingTo, let tab = page else { return }
        self.leavingTo = nil
        tab.load(leavingTo)
    }

    /// The page saved from here, as the address menu's Save does, with the
    /// article's own title; the sheet comes up over Reader.
    private func save() {
        guard let saved else { return }
        SavedSheets.save(url, title: article?.title ?? page?.title ?? "", in: saved, from: page) { [weak self] in
            self?.markSaved()
        }
        markSaved()
    }

    private func markSaved() {
        pill.saved = saved?.contains(url) == true
    }

    /// The phone's text size against the default, so Reader grows with it.
    private var scale: Double {
        UIFontMetrics(forTextStyle: .body).scaledValue(for: 100, compatibleWith: traitCollection) / 100
    }

    /// The colours on everything that isn't the page: the sheet, the pill.
    private func paint() {
        let colours = colours
        // A private tab's Reader is Private's dark, whatever the app's look.
        overrideUserInterfaceStyle = colours.style == .unspecified && page?.space != nil ? .dark : colours.style
        view.backgroundColor = colours.ground
        web.backgroundColor = colours.ground
        web.scrollView.backgroundColor = colours.ground
        pill.paint(tone: overrideUserInterfaceStyle, colours: colours)
        let ground = colours.ground.resolvedColor(with: UITraitCollection(userInterfaceStyle:
            overrideUserInterfaceStyle == .unspecified ? traitCollection.userInterfaceStyle : overrideUserInterfaceStyle))
        fade.colors = [ground.cgColor, ground.withAlphaComponent(0).cgColor]
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame.size.width = view.bounds.width
        CATransaction.commit()
    }

    /// The style, changed in place: the line at the top of the screen stays
    /// there while the text around it moves.
    private func restyle() {
        paint()
        guard shown else { return }
        let script = """
        (() => {
            const h = document.documentElement;
            const at = document.elementFromPoint(innerWidth / 2, 24);
            const before = at ? at.getBoundingClientRect().top : 0;
            h.dataset.face = "\(style.face.rawValue)";
            h.dataset.theme = "\(style.theme.rawValue)";
            h.setAttribute("style", "\(ReaderPage.variables(style, scale: scale))");
            if (at && scrollY > 0) scrollBy(0, at.getBoundingClientRect().top - before);
        })()
        """
        web.evaluateJavaScript(script, in: nil, in: .defaultClient) { _ in }
    }

    private func change(_ apply: (inout ReaderStyle) -> Void) {
        apply(&style)
        ReaderStore.shared.style = style
        restyle()
        pill.style.contextMenuInteraction?.updateVisibleMenu { [weak self] menu in
            guard let self else { return menu }
            return menu.replacingChildren(styleItems())
        }
    }

    /// Smaller and larger, serif or sans, the theme, and this site always
    /// in Reader. The menu stays up while the text changes under it.
    private func styleItems() -> [UIMenuElement] {
        let percent = Int((style.size / ReaderStyle.sizes[4] * 100).rounded())
        let smaller = UIAction(title: "Smaller", image: UIImage(systemName: "textformat.size.smaller"),
                               attributes: style.canShrink ? .keepsMenuPresented : [.keepsMenuPresented, .disabled]) { [weak self] _ in
            self?.change { $0.smaller() }
        }
        let size = UIAction(title: "\(percent)%", attributes: .keepsMenuPresented) { [weak self] _ in
            self?.change { $0.sizeIndex = ReaderStyle().sizeIndex }
        }
        size.accessibilityLabel = "Text size \(percent) percent, reset"
        let larger = UIAction(title: "Larger", image: UIImage(systemName: "textformat.size.larger"),
                              attributes: style.canGrow ? .keepsMenuPresented : [.keepsMenuPresented, .disabled]) { [weak self] _ in
            self?.change { $0.larger() }
        }
        let sizes = UIMenu(options: .displayInline, children: [smaller, size, larger])
        sizes.preferredElementSize = .small

        let faces = UIMenu(options: .displayInline, children: ReaderStyle.Face.allCases.map { face in
            UIAction(title: face == .serif ? "Serif" : "Sans Serif", attributes: .keepsMenuPresented, state: style.face == face ? .on : .off) { [weak self] _ in
                self?.change { $0.face = face }
            }
        })
        let themes = UIMenu(options: .displayInline, children: ReaderStyle.Theme.allCases.map { theme in
            // No pictures, so the themes line up with the faces above them.
            let title = switch theme {
            case .auto: "Match Field"
            case .paper: "Paper"
            case .night: "Night"
            }
            return UIAction(title: title, attributes: .keepsMenuPresented,
                            state: style.theme == theme ? .on : .off) { [weak self] _ in
                self?.change { $0.theme = theme }
            }
        })
        var items: [UIMenuElement] = [sizes, faces, themes]
        if let tab = page, let site = SiteStore.site(of: url) {
            let always = ReaderStore.shared.always(for: url, in: tab.space)
            items.append(UIMenu(options: .displayInline, children: [
                UIAction(title: "Always Use Reader", subtitle: site, image: UIImage(systemName: "text.page"),
                         state: always ? .on : .off) { [weak tab, url] _ in
                    guard let tab else { return }
                    ReaderStore.shared.setAlways(!always, for: url, in: tab.space)
                },
            ]))
        }
        return items
    }

    private func fail() {
        page?.announce("Reader can't read this page.")
        dismiss(animated: true)
    }

    /// In quickly, once laid out, where you were last time.
    private func reveal() {
        guard !shown else { return }
        shown = true
        if let tab = page, let place = ReaderStore.shared.place(in: tab, for: url), place > 0 {
            let scroll = web.scrollView
            scroll.layoutIfNeeded()
            let length = max(0, scroll.contentSize.height - scroll.bounds.height)
            scroll.contentOffset.y = (place * length).rounded()
        }
        SurfaceMotion.animate(.quick) { self.web.alpha = 1 }
    }

    /// Down the page the pill goes, so there's only the text; back up, or at
    /// the end, it comes back.
    private func showPill(_ show: Bool) {
        guard show != pillShown else { return }
        pillShown = show
        SurfaceMotion.animate(.settle) {
            self.pill.alpha = show ? 1 : 0
            self.pill.transform = show ? .identity : CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.94, y: 0.94)
        }
        pill.isUserInteractionEnabled = show
    }
}

extension ReaderView: WKNavigationDelegate {
    /// The document itself, and a jump to a footnote in it, stay; a link
    /// anywhere else closes Reader and goes there in the tab.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        guard let target = action.request.url else { return decisionHandler(.cancel) }
        if target.scheme == "about" { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        guard action.navigationType == .linkActivated, action.targetFrame?.isMainFrame != false else { return }
        leavingTo = target
        dismiss(animated: true)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        reveal()
    }
}

extension ReaderView: UIScrollViewDelegate {
    /// The pill says the site at the top, and once you're reading, how long
    /// the rest takes.
    private func sayLeft(y: CGFloat, end: CGFloat) {
        guard let article, end > 0 else { return }
        let read = min(max(y / end, 0), 1)
        let left = Int((Double(article.minutes) * (1 - read)).rounded(.up))
        let text = y < 120 || left < 1 ? article.site ?? "" : "\(left) min left"
        if pill.label.text != text { pill.label.text = text }
    }

    func scrollViewDidScroll(_ scroll: UIScrollView) {
        let y = scroll.contentOffset.y
        let end = scroll.contentSize.height - scroll.bounds.height
        sayLeft(y: y, end: end)
        let faded: Float = y > 12 ? 1 : 0
        if fade.opacity != faded {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fade.opacity = faded
            CATransaction.commit()
        }
        guard scroll.isTracking || scroll.isDecelerating else { return }
        if y < 40 || y > end - 40 { return showPill(true) }
        let moving = scroll.panGestureRecognizer.velocity(in: scroll).y
        if moving < -40 { showPill(false) } else if moving > 40 { showPill(true) }
    }
}

/// Reader's pill: close on the left, the site in the middle, Save and the
/// text's style on the right. The bar's own surface, in the bar's chosen look.
final class ReaderPill: UIView {
    let close = UIButton(type: .system)
    let save = UIButton(type: .system)
    let style = UIButton(type: .system)
    let label = UILabel()
    private var symbol: UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(font: .systemFont(ofSize: AddressField.font.pointSize, weight: .medium))
    }
    /// The page is in Saved: the mark is filled.
    var saved = false {
        didSet {
            save.setImage(UIImage(systemName: saved ? "bookmark.fill" : "bookmark", withConfiguration: symbol), for: .normal)
            save.accessibilityLabel = saved ? "Edit Saved Page" : "Save"
        }
    }
    private let surface = SurfaceBackground()

    override init(frame: CGRect) {
        super.init(frame: frame)
        surface.look = BarLook(rawValue: UserDefaults.standard.string(forKey: "bar.look") ?? "") ?? .glass
        surface.frame = bounds
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(surface)

        let symbol = UIImage.SymbolConfiguration(font: .systemFont(ofSize: AddressField.font.pointSize, weight: .medium))
        close.setImage(UIImage(systemName: "chevron.down", withConfiguration: symbol), for: .normal)
        close.accessibilityLabel = "Close Reader"
        close.accessibilityIdentifier = "reader.close"
        style.setImage(UIImage(systemName: "textformat.size", withConfiguration: symbol), for: .normal)
        style.showsMenuAsPrimaryAction = true
        style.accessibilityLabel = "Text"
        style.accessibilityIdentifier = "reader.style"
        save.setImage(UIImage(systemName: "bookmark", withConfiguration: symbol), for: .normal)
        save.accessibilityLabel = "Save"
        save.accessibilityIdentifier = "reader.save"
        label.font = AddressField.font
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingMiddle
        label.maximumContentSizeCategory = .accessibilityMedium
        label.accessibilityTraits = .header

        for view in [close, save, style, label] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            close.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 44),
            close.heightAnchor.constraint(equalToConstant: 44),
            style.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            style.centerYAnchor.constraint(equalTo: centerYAnchor),
            style.widthAnchor.constraint(equalToConstant: 44),
            style.heightAnchor.constraint(equalToConstant: 44),
            save.trailingAnchor.constraint(equalTo: style.leadingAnchor),
            save.centerYAnchor.constraint(equalTo: centerYAnchor),
            save.widthAnchor.constraint(equalToConstant: 44),
            save.heightAnchor.constraint(equalToConstant: 44),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: close.trailingAnchor, constant: Bar.addressPadding),
            label.trailingAnchor.constraint(lessThanOrEqualTo: save.leadingAnchor, constant: -Bar.addressPadding),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        // In the middle of the pill, as the bar's host is, where it fits.
        let centred = label.centerXAnchor.constraint(equalTo: centerXAnchor)
        centred.priority = .defaultHigh
        centred.isActive = true
        accessibilityElements = [close, label, save, style]
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        surface.radius = bounds.height / 2
    }

    /// In the theme's colours: Paper's pill is Paper's, not Field's.
    func paint(tone: UIUserInterfaceStyle, colours: ReaderColours) {
        surface.tone = tone
        surface.colours = colours.style == .unspecified ? nil : (colours.ground, colours.ink, colours.raised)
        close.tintColor = colours.ink
        save.tintColor = colours.ink
        style.tintColor = colours.ink
        label.textColor = colours.muted
    }
}
