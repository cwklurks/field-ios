import FieldKit
import UIKit
import WebKit

/// `‹  host  ▢1`: the one bar, at the bottom, whose parts never move. Scrolling
/// down the page shrinks it to a pill holding only the host; scrolling up or a
/// tap brings it back. It is drawn on the surface (FieldSurface), which is also
/// the field: a tap on the address turns the one into the other.
enum Bar {
    static let height: CGFloat = 50
    static let pillHeight: CGFloat = 34
    /// The address's size in the pill.
    static let pillScale: CGFloat = 0.82
    /// From the screen's sides.
    static let margin: CGFloat = 16
    /// How much of the page, above the safe area, the whole bar covers.
    static let clearance: CGFloat = height + 8
    /// Either side of the address, inside its slot.
    static let addressPadding: CGFloat = 10

    /// What the bar says about a page: its host, without the www. Nil for a
    /// blank tab, which asks for an address instead.
    static func host(of url: URL?) -> String? {
        guard let host = url?.host(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    static let placeholder = "Search or enter an address"
}

/// The bar's buttons, laid out for a shrink: back and tabs at the ends,
/// fading out over the first half, the address between them, scaled down
/// rather than cut shorter. Colours resolve in the look the surface gives it
/// (the page's tone, for glass).
final class BarContent: UIView {
    let back = UIButton(type: .custom)
    let address = UIButton(type: .custom)
    let tabs = UIButton(type: .custom)
    /// The address's text: the host, or the placeholder.
    let label = UILabel()
    private let ring = RingView()
    /// Reader's mark after the host, once the page reads as an article: a
    /// tap opens Reader. Where the ring was, which has gone by then.
    let reader = UIButton(type: .custom)
    private let readerMark = UIImageView()
    var readable = false {
        didSet {
            guard readable != oldValue else { return }
            SurfaceMotion.animate(.quick) { self.readerMark.alpha = self.readable ? 1 : 0 }
            readerReachable()
        }
    }
    private var collapsed = false

    /// Tappable, and there for VoiceOver, only while it shows.
    private func readerReachable() {
        reader.isUserInteractionEnabled = readable && !collapsed
        reader.accessibilityElementsHidden = !readable || collapsed
    }
    private let count = UILabel()

    /// The back button's long-press list, asked for when it opens.
    var history: () -> (back: [WKBackForwardListItem], forward: [WKBackForwardListItem]) = { ([], []) }
    var goBack: () -> Void = {}
    var go: (WKBackForwardListItem) -> Void = { _ in }
    var showTabs: () -> Void = {}
    /// The tabs button's long-press menu.
    var newTab: () -> Void = {}
    var reopenClosedTab: () -> Void = {}
    /// Whether there's a closed tab to reopen, asked for when the menu opens.
    var canReopen: () -> Bool = { false }
    /// The closed tabs as cards (ClosedShelf); nil while there are none.
    var closedMenu: () -> UIMenuElement? = { nil }
    /// How many tabs are open. What it reads is watched: the count changes
    /// with the tabs, and nothing else on the bar is redone for it.
    var tabCount: () -> Int = { 1 } {
        didSet { setNeedsUpdateProperties() }
    }

    private var canGoBack = false
    /// A blank tab: the placeholder, muted.
    private(set) var blank = true
    /// A private tab: the Mac's mark before the host, quiet.
    var privately = false { didSet { if privately != oldValue { say(shown, again: true) } } }
    /// Quiet is on for the page: its mark before the host, as quiet.
    var quiet = false { didSet { if quiet != oldValue { say(shown, again: true) } } }
    /// A Focus session is on: its mark before the host, as quiet (FocusMark).
    var focusMark: FocusMark.State? { didSet { if focusMark != oldValue { say(shown, again: true) } } }
    /// After the host, quieter: a PDF's page, "3 of 12". The host stays
    /// first, so a PDF's own words never stand where the site's name does.
    var note: String? { didSet { if note != oldValue { say(shown, again: true) } } }
    /// The last URL `say` was given.
    private var shown: URL?
    /// The look the bar's ink is drawn in: the page's tone under glass.
    /// Only what's drawn takes it, never the buttons, so their menus open
    /// in the app's own look and not the page's.
    var tone: UIUserInterfaceStyle = .unspecified {
        didSet {
            guard tone != oldValue else { return }
            [label, ring, readerMark, count, back.imageView].forEach { $0?.overrideUserInterfaceStyle = tone }
            paint()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let symbol = UIImage.SymbolConfiguration(font: .systemFont(ofSize: AddressField.font.pointSize, weight: .medium))
        back.setImage(UIImage(systemName: "chevron.left", withConfiguration: symbol), for: .normal)
        back.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.historyMenu() ?? [])
        }])
        back.addAction(UIAction { [weak self] _ in self?.goBack() }, for: .primaryActionTriggered)
        back.accessibilityLabel = "Back"
        back.accessibilityIdentifier = "bar.back"

        label.font = AddressField.font
        label.adjustsFontForContentSizeCategory = true
        label.lineBreakMode = .byTruncatingMiddle
        label.textAlignment = .center
        label.isAccessibilityElement = false
        address.addSubview(label)
        address.addSubview(ring)
        address.accessibilityIdentifier = "bar.address"
        // The finger on the address: it dims at once, the frame after the
        // touch, and is whole again however the finger leaves. A tap that
        // opens the field hides it in the same turn, so that frame never
        // shows it whole; one on the pill grows the bar with it whole.
        address.addAction(UIAction { [weak self] _ in self?.address.alpha = 0.5 }, for: .touchDown)
        address.addAction(UIAction { [weak self] _ in self?.address.alpha = 1 },
                          for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])

        count.text = "1"
        // Grows with the text, up to what its 22 pt box holds.
        count.font = .systemFont(ofSize: min(UIFontMetrics(forTextStyle: .footnote).scaledValue(for: Ramp.label.size), 16),
                                 weight: .medium)
        count.textAlignment = .center
        count.layer.borderWidth = 1.5
        count.layer.cornerRadius = Radius.icon(22)
        count.layer.cornerCurve = .continuous
        count.isUserInteractionEnabled = false
        tabs.addSubview(count)
        tabs.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.tabsMenu() ?? [])
        }])
        tabs.addAction(UIAction { [weak self] _ in self?.showTabs() }, for: .primaryActionTriggered)
        tabs.accessibilityLabel = "Tabs"
        tabs.accessibilityIdentifier = "bar.tabs"

        readerMark.image = UIImage(systemName: "text.page", withConfiguration: UIImage.SymbolConfiguration(
            font: .systemFont(ofSize: AddressField.font.pointSize * 0.8, weight: .medium)))
        readerMark.contentMode = .center
        readerMark.alpha = 0
        reader.addSubview(readerMark)
        reader.accessibilityLabel = "Show Reader"
        reader.accessibilityIdentifier = "bar.reader"

        [back, address, reader, tabs].forEach(addSubview)
        accessibilityIdentifier = "bar"
        accessibilityElements = [back, address, reader, tabs]
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.paint() }
        say(nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateProperties() {
        super.updateProperties()
        let number = "\(tabCount())"
        count.text = number
        tabs.accessibilityValue = number
        // By its bounds, so it stays centred on the button.
        count.bounds.size.width = max(22, count.intrinsicContentSize.width + 8)
    }

    /// What the tab says now.
    func show(url: URL?, loading: Bool, canGoBack: Bool, canGoForward: Bool) {
        say(url)
        ring.loading = loading
        self.canGoBack = canGoBack
        back.isEnabled = canGoBack || canGoForward
        paint()
    }

    /// The address for `url`: its host, or for a page with none (a `data:`
    /// page) its scheme, as the Mac says; the placeholder only for a blank
    /// tab. Go says the new host at once, before the tab has caught up.
    func say(_ url: URL?, again: Bool = false) {
        let text = url.map { Bar.host(of: $0) ?? $0.scheme.map { $0 + ":" } ?? "" } ?? Bar.placeholder
        blank = url == nil
        shown = url
        guard again || address.accessibilityLabel != text else { return paint() }
        // The marks go with an address. A private new tab is plain to see,
        // and the placeholder with the mark didn't fit, cut in its middle.
        label.attributedText = url == nil ? nil : line(text)
        if url == nil { label.text = text }
        address.accessibilityLabel = text
        let said = url == nil ? [] : [quiet ? "Quiet" : nil, focusMark != nil ? "Focus on" : nil,
                                      note.map { $0.first?.isNumber == true ? "Page " + $0 : $0 }].compactMap { $0 }
        address.accessibilityValue = said.isEmpty ? nil : said.joined(separator: ", ")
        paint()
        setNeedsLayout()
    }

    /// The host with its marks: Private, Quiet and Focus before it, a PDF's
    /// page (or "Offline copy") after. The host is never cut for a mark:
    /// where they don't all fit, Quiet's goes first, then Focus's. Private's
    /// and the page stay, and a host still too long loses its start, so the
    /// end of the domain stays. VoiceOver still hears every one.
    private func line(_ host: String) -> NSAttributedString {
        let size = label.font.pointSize * 0.8
        let tinted = { (image: UIImage?) in
            image.map { NSTextAttachment(image: $0.withTintColor(Palette.UI.muted, renderingMode: .alwaysOriginal)) }
        }
        var quiet = quiet
        var focus = focusMark != nil
        var text = host
        let room = max(room - 120, 60) - 2 * Bar.addressPadding
        while true {
            let line = NSMutableAttributedString()
            let marks = [privately ? tinted(PrivateMark.image(pointSize: size, weight: .medium)) : nil,
                         quiet ? tinted(QuietMark.image(pointSize: size)) : nil,
                         focus ? focusMark.map { FocusMark.attachment($0, beside: label.font) } : nil].compactMap { $0 }
            for mark in marks {
                line.append(NSAttributedString(attachment: mark))
                line.append(NSAttributedString(string: "  ", attributes: [.font: label.font as Any]))
            }
            line.append(NSAttributedString(string: text, attributes: [.font: label.font as Any]))
            if let noted { line.append(noted) }
            guard self.room > 0, ceil(line.size().width) > room else { return line }
            if quiet {
                quiet = false
            } else if focus {
                focus = false
            } else if text.count > 4 {
                text = "…" + text.dropFirst(text.hasPrefix("…") ? 2 : 1)
            } else {
                return line
            }
        }
    }

    /// The bar's width unshrunk (BarGeometry's room), which the marks are
    /// fitted to.
    var room: CGFloat = 0 { didSet { if room != oldValue { say(shown, again: true) } } }

    /// The note as it's drawn after the host.
    private var noted: NSAttributedString? {
        guard let note else { return nil }
        let size = label.font.pointSize * 0.86
        return NSAttributedString(string: "  " + note, attributes: [
            .foregroundColor: Palette.UI.muted,
            .font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: .regular),
        ])
    }

    private func paint() {
        let ink = Palette.UI.ink
        label.textColor = blank ? Palette.UI.muted : ink
        back.tintColor = canGoBack ? ink : Palette.UI.faint
        count.textColor = ink
        count.layer.borderColor = ink.resolvedColor(with: traitCollection.modifyingTraits { if tone != .unspecified { $0.userInterfaceStyle = tone } }).cgColor
        ring.colour = Palette.UI.muted
        readerMark.tintColor = ink
    }

    /// The address at its natural width, with its padding, untruncated.
    var idealAddressWidth: CGFloat {
        ceil(label.intrinsicContentSize.width) + 2 * Bar.addressPadding
    }

    /// Lays the buttons out across `bounds` for the shrink `g` was worked out
    /// for. Without `ends`, back and tabs are gone: the field is up.
    func lay(_ g: BarGeometry, amount: CGFloat, ends shown: Bool = true) {
        let mid = CGPoint(x: bounds.midX, y: bounds.midY)
        address.bounds = CGRect(x: 0, y: 0, width: g.slot, height: 44)
        address.center = mid
        address.transform = CGAffineTransform(scaleX: g.scale, y: g.scale)
        label.frame = address.bounds.insetBy(dx: Bar.addressPadding, dy: 0)
        // Just after the text, wherever the text ends.
        ring.frame = CGRect(x: label.frame.midX + textWidth / 2 + 8, y: address.bounds.midY - 5, width: 10, height: 10)

        let a = min(max(amount, 0), 1)
        let ends = shown ? max(0, 1 - a * 2) : 0
        back.frame = CGRect(x: 3, y: mid.y - 22, width: 44, height: 44)
        tabs.frame = CGRect(x: bounds.width - 47, y: mid.y - 22, width: 44, height: 44)
        count.frame = CGRect(x: 0, y: 0, width: max(22, count.intrinsicContentSize.width + 8), height: 22)
        count.center = CGPoint(x: 22, y: 22)
        back.alpha = ends
        tabs.alpha = ends
        back.isUserInteractionEnabled = a < 0.5
        tabs.isUserInteractionEnabled = a < 0.5
        // Just after the text, as the ring is, and gone with the ends.
        let after = mid.x + (textWidth / 2 + 4) * g.scale
        reader.frame = CGRect(x: after, y: mid.y - 22, width: 32, height: 44)
        readerMark.frame = CGRect(x: 0, y: 0, width: 26, height: 44)
        reader.alpha = ends
        collapsed = a >= 0.5
        readerReachable()
    }

    /// How wide the address's text is drawn, before any scaling.
    private var textWidth: CGFloat {
        min(ceil(label.intrinsicContentSize.width), label.bounds.width)
    }

    /// Where the address's text starts, in this view, as laid out.
    var textStart: CGFloat {
        address.center.x - textWidth / 2 * address.transform.a
    }

    private func tabsMenu() -> [UIMenuElement] {
        var items: [UIMenuElement] = [UIAction(title: "New Tab", image: UIImage(systemName: "plus")) { [weak self] _ in
            self?.newTab()
        }]
        if canReopen() {
            items.append(UIAction(title: "Reopen Closed Tab", image: UIImage(systemName: "arrow.uturn.backward")) { [weak self] _ in
                self?.reopenClosedTab()
            })
        }
        if let closed = closedMenu() { items.append(closed) }
        return items
    }

    private func historyMenu() -> [UIMenuElement] {
        let (back, forward) = history()
        var sections: [UIMenuElement] = [UIMenu(options: .displayInline, children: back.reversed().map(item))]
        if !forward.isEmpty {
            sections.append(UIMenu(title: "Forward", options: .displayInline, children: forward.map(item)))
        }
        return sections
    }

    private func item(_ entry: WKBackForwardListItem) -> UIAction {
        let title = entry.title.flatMap { $0.isEmpty ? nil : $0 } ?? Address.pretty(entry.url)
        return UIAction(title: title) { [weak self] _ in self?.go(entry) }
    }
}

/// An almost-closed ring, turning, beside the address while a page loads.
/// Core Animation turns it, so it keeps turning whatever the main thread does.
final class RingView: UIView {
    var colour: UIColor = Palette.UI.muted {
        didSet { paint() }
    }
    /// In and out on the quick fade, beside an address that may be moving:
    /// a blink drew the eye, and a load that stops and starts again at once
    /// (a redirect) blinked it twice.
    var loading = false {
        didSet {
            guard loading != oldValue else { return }
            if loading { isHidden = false }
            SurfaceMotion.animate(.quick) { self.alpha = self.loading ? 1 : 0 } completion: { [weak self] _ in
                guard let self, !loading else { return }
                isHidden = true
            }
        }
    }
    private let shape = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        alpha = 0
        shape.fillColor = nil
        shape.lineWidth = 1.4
        shape.lineCap = .round
        shape.strokeEnd = 0.78
        layer.addSublayer(shape)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.paint() }
        paint()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func paint() {
        shape.strokeColor = colour.resolvedColor(with: traitCollection).withAlphaComponent(0.7).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shape.frame = bounds
        shape.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 0.7, dy: 0.7)).cgPath
    }

    override var isHidden: Bool {
        didSet { turn() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        turn()
    }

    private func turn() {
        guard window != nil, !isHidden else { return shape.removeAnimation(forKey: "turn") }
        guard shape.animation(forKey: "turn") == nil else { return }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = 2 * Double.pi
        spin.duration = 0.85
        spin.repeatCount = .infinity
        shape.add(spin, forKey: "turn")
    }
}
