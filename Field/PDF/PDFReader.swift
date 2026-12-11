// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import PDFKit
import SwiftUI
import UIKit
import WebKit

/// A PDF, read: its pages one under another, scrolled and pinched like a
/// page, with text to select and find. Until the file is here it says
/// what's coming and how much has; if it never comes, why, in the page's
/// place.
///
/// It lies over a tab's web view, as its subview (TabPDF), so whatever
/// moves the page moves it: the swipe back, the carousel, the grid. Its
/// scrolling is handed to whoever the web view's own scrolling goes to,
/// which is how the bar shrinks under a PDF as it does under a page.
final class PDFReader: UIView, PDFViewDelegate {
    /// The PDF's address, or its file's for one opened from Downloads.
    let url: URL
    let pages = PDFView()
    private let status: PDFStatus
    private var cover: UIView?
    private weak var scroll: UIScrollView?
    private var watching: NSKeyValueObservation?
    private var fitted: CGFloat = 0
    /// What the bar's clearance adds under the last page; none in a sheet.
    var clearance: CGFloat = Bar.clearance { didSet { setNeedsLayout() } }

    /// The page on screen, counting from 0, and how many there are.
    var turned: (Int, Int) -> Void = { _, _ in }
    /// A link in the PDF to somewhere on the web.
    var followed: (URL) -> Void = { _ in }
    var retry: () -> Void = {}

    private(set) var document: PDFDocument?

    init(url: URL, name: String) {
        self.url = url
        status = PDFStatus(name: name)
        super.init(frame: .zero)
        backgroundColor = PDFLook.ground
        accessibilityIdentifier = "pdf"

        pages.displayMode = .singlePageContinuous
        pages.displayDirection = .vertical
        pages.displaysPageBreaks = true
        pages.pageBreakMargins = UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
        pages.pageShadowsEnabled = false
        pages.autoScales = true
        pages.backgroundColor = PDFLook.ground
        pages.isFindInteractionEnabled = true
        pages.delegate = self
        pages.alpha = 0
        pages.accessibilityIdentifier = "pdf.pages"
        addSubview(pages)

        let host = UIHostingController(rootView: PDFOpening(status: status) { [weak self] in self?.retry() })
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        cover = host.view
        addSubview(host.view)

        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pages)
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - what it shows

    /// How much of the file is here, 0 to 1.
    func progress(_ fraction: Double) {
        status.fraction = max(status.fraction, min(max(fraction, 0), 1))
    }

    /// The file never came, or isn't a PDF: one sentence, and another go.
    func fail(_ message: String, action: String = "Try again") {
        status.action = action
        status.failure = message
        cover?.isHidden = false
        cover?.alpha = 1
        pages.alpha = 0
    }

    /// The sentence it's showing in the pages' place, if it is.
    var failure: String? { status.failure }

    /// Trying again: back to waiting.
    func wait() {
        status.failure = nil
        status.fraction = 0
    }

    /// The document, on the page it was left on (counting from 0).
    func show(_ document: PDFDocument, at page: Int?) {
        self.document = document
        status.failure = nil
        pages.document = document
        setNeedsLayout()
        layoutIfNeeded()
        fit()
        watchScroll()
        // Scaled now and not on the next pass, which would move the place
        // taken here.
        let scale = pages.scaleFactorForSizeToFit
        if scale > 0 {
            pages.scaleFactor = scale
            pages.autoScales = true
        }
        go(to: min(page ?? 0, document.pageCount - 1))
        pageChanged()
        // In on the quick fade, as a page comes in when it first paints.
        SurfaceMotion.animate(.quick) {
            self.pages.alpha = 1
            self.cover?.alpha = 0
        } completion: { _ in
            if self.document != nil { self.cover?.isHidden = true }
        }
    }

    /// Counting from 0; nil until there's a document.
    var page: Int? {
        guard let document, let current = pages.currentPage else { return nil }
        return document.index(for: current)
    }

    func go(to index: Int) {
        guard let there = document?.page(at: index) else { return }
        go(to: PDFDestination(page: there, at: CGPoint(x: 0, y: there.bounds(for: pages.displayBox).maxY)))
    }

    /// PDFKit puts a destination at the very top, behind the status bar;
    /// this puts it under it.
    func go(to destination: PDFDestination) {
        pages.go(to: destination)
        guard let scroll, let page = destination.page else { return }
        let box = page.bounds(for: pages.displayBox)
        // A destination may leave its height unsaid: the page's top then.
        let named = destination.point.y
        let y = named >= box.minY && named <= box.maxY ? named : box.maxY
        let edge = pages.convert(CGPoint(x: box.minX, y: y), from: page).y
        // The top of a page takes the gap over it along.
        let gap = y == box.maxY ? pages.pageBreakMargins.top * pages.scaleFactor : 0
        let top = -scroll.contentInset.top
        let end = max(top, scroll.contentSize.height + scroll.contentInset.bottom - scroll.bounds.height)
        let wanted = scroll.contentOffset.y + edge - scroll.contentInset.top - gap
        scroll.contentOffset = CGPoint(x: scroll.contentOffset.x, y: min(max(wanted, top), end))
    }

    var findInteraction: UIFindInteraction? {
        document == nil ? nil : pages.findInteraction
    }

    /// What's on screen, `width` points wide, for the tab's card.
    func picture(width: CGFloat) -> UIImage? {
        guard document != nil, bounds.width > 0, window != nil else { return nil }
        let size = CGSize(width: width, height: (bounds.height * width / bounds.width).rounded())
        return UIGraphicsImageRenderer(size: size).image { _ in
            drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
        }
    }

    // MARK: - layout

    override func layoutSubviews() {
        super.layoutSubviews()
        pages.frame = bounds
        cover?.frame = bounds
        inset()
        // A new width (the phone turned): fitted again to it.
        if document != nil, fitted != bounds.width { fit() }
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    /// A page as wide as the screen is the smallest it gets.
    private func fit() {
        guard bounds.width > 0 else { return }
        fitted = bounds.width
        pages.autoScales = true
        let fit = pages.scaleFactorForSizeToFit
        guard fit > 0 else { return }
        pages.minScaleFactor = fit
        pages.maxScaleFactor = max(fit * 6, 4)
    }

    /// The first page starts under the status bar and the last ends over
    /// the bar, and both scroll on under them.
    private func inset() {
        guard let scroll = scroll ?? pages.subviews.lazy.compactMap({ $0 as? UIScrollView }).first else { return }
        let wanted = UIEdgeInsets(top: safeAreaInsets.top, left: 0, bottom: safeAreaInsets.bottom + clearance, right: 0)
        scroll.contentInsetAdjustmentBehavior = .never
        if scroll.contentInset != wanted {
            let atTop = scroll.contentOffset.y <= -scroll.contentInset.top + 1
            scroll.contentInset = wanted
            scroll.verticalScrollIndicatorInsets = wanted
            if atTop { scroll.contentOffset.y = -wanted.top }
        }
        scroll.topEdgeEffect.style = .soft
        // A sheet's bar is solid, with nothing under it to soften.
        scroll.topEdgeEffect.isHidden = clearance == 0
    }

    // MARK: - scrolling, for the bar

    private func watchScroll() {
        guard let found = pages.subviews.lazy.compactMap({ $0 as? UIScrollView }).first, found !== scroll else { return }
        scroll = found
        inset()
        watching = found.observe(\.contentOffset) { [weak self] scroll, _ in
            MainActor.assumeIsolated { self?.listener?.scrollViewDidScroll?(scroll) }
        }
        found.panGestureRecognizer.addTarget(self, action: #selector(dragged(_:)))
    }

    /// Whoever hears the web view scroll: the bar's shrink (PageView).
    private var listener: UIScrollViewDelegate? {
        var above = superview
        while let view = above {
            if let web = view as? WKWebView { return web.scrollView.delegate }
            above = view.superview
        }
        return nil
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        guard let scroll else { return }
        switch pan.state {
        case .began:
            listener?.scrollViewWillBeginDragging?(scroll)
        case .ended, .cancelled:
            // A scroll view's speed is in points a millisecond, and it
            // coasts about half a second's worth of it.
            let speed = -pan.velocity(in: self).y / 1000
            var landing = CGPoint(x: scroll.contentOffset.x, y: scroll.contentOffset.y + speed * 499)
            let top = -scroll.adjustedContentInset.top
            let end = max(top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            landing.y = min(max(landing.y, top), end)
            listener?.scrollViewWillEndDragging?(scroll, withVelocity: CGPoint(x: 0, y: speed), targetContentOffset: &landing)
        default:
            break
        }
    }

    @objc private func pageChanged() {
        guard let document, let page else { return }
        turned(page, document.pageCount)
    }

    // MARK: - PDFViewDelegate

    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased()) else { return }
        followed(url)
    }
}

/// What the reader says before the pages are there.
@MainActor @Observable final class PDFStatus {
    let name: String
    var fraction: Double = 0
    var failure: String?
    var action = "Try again"

    init(name: String) {
        self.name = name
    }
}

/// The PDF's name and a line that fills as it arrives; or the one sentence
/// for why it didn't, as a page that didn't load says it.
struct PDFOpening: View {
    let status: PDFStatus
    let retry: () -> Void

    var body: some View {
        ZStack {
            if let failure = status.failure {
                Trouble(message: failure, action: status.action, retry: retry)
            } else {
                VStack(spacing: 14) {
                    Text(status.name)
                        .ramp(.message)
                        .foregroundStyle(Palette.muted)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Capsule()
                        .fill(Palette.ink.opacity(0.08))
                        .frame(width: 120, height: 3)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(Palette.ink.opacity(0.55))
                                .frame(width: 120 * status.fraction)
                                .animation(Motion.quick, value: status.fraction)
                        }
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 40)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Opening \(status.name)")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: PDFLook.ground))
        .dynamicTypeSize(...Ramp.cap)
    }
}
