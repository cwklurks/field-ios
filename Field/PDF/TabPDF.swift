// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import PDFKit
import UIKit
import WebKit

/// A tab's PDF. A PDF a page shows (not one it hands over to keep, which
/// is a download) is read in Field's own reader, not WebKit's viewer:
///
/// 1. The response is a PDF, so the load becomes a download into the
///    reader's folder (PDFFetch): the one request the page made, no second.
/// 2. The tab goes to the reader's own address for it (PDFAddress), which
///    the web view commits like any page. Back, forward, sleep and the
///    session then hold the PDF with nothing of their own to keep.
/// 3. The reader goes over the web view as the file starts to arrive, and
///    again whenever that address commits (back, forward, a tab waking).
///    It opens the file: the one arriving, one read before, a saved page's
///    copy, or fetched now.
///
/// Why not WebKit's viewer: it has no way to hand over the file (so nothing
/// to keep for offline), no outline or thumbnails, and it forgets the page.
@MainActor final class TabPDF {
    private weak var tab: Tab?
    /// A private tab's: its files stay in Private's folder, its places in memory.
    private let secret: Bool
    private(set) var reader: PDFReader?
    /// A response that's a PDF, about to become a download.
    private var coming: URL?
    private var fetch: PDFFetch?
    /// The PDF whose own page the web view has committed under the reader.
    private var landed: URL?
    /// The file the reader has open.
    private(set) var file: URL?
    /// A private tab's places, gone with it.
    private let ownPlaces = PDFPlaceStore(file: nil)
    private var waiting: [CheckedContinuation<URL?, Never>] = []

    init(_ tab: Tab) {
        self.tab = tab
        secret = tab.space != nil
    }

    private var places: PDFPlaceStore { secret ? ownPlaces : .shared }

    // MARK: - from the tab

    /// Whether a response the page would show is a PDF for the reader.
    func reads(_ response: WKNavigationResponse) -> Bool {
        guard response.isForMainFrame, PDFAddress.isPDF(mime: response.response.mimeType),
              let url = response.response.url, PDFAddress.inner(for: url) != nil else { return false }
        coming = url
        return true
    }

    /// The download that response became: the PDF, on its way. The tab
    /// goes to the reader's address at once, where what has arrived shows.
    func takes(_ download: WKDownload) -> Bool {
        guard let url = coming, let tab, let inner = PDFAddress.inner(for: url) else { return false }
        coming = nil
        guard let file = PDFFiles.file(for: url, secret: secret, in: tab.space) else {
            download.cancel(nil)
            tab.announce("Couldn't open that PDF.")
            return true
        }
        fetch?.cancel()
        let fetch = PDFFetch(url: url, file: file)
        self.fetch = fetch
        fetch.begin(download)
        // The reader is up now, not when its page commits: that can be a
        // new web process away.
        if let web = tab.web {
            close(keeping: url)
            raise(url, over: web)
        }
        // After WebKit has finished turning the load into the download.
        DispatchQueue.main.async { [weak tab] in tab?.web?.load(URLRequest(url: inner)) }
        return true
    }

    /// A page committed: the reader goes over its own, and off any other.
    func committed(_ url: URL?) {
        guard let tab, let web = tab.web, let real = PDFAddress.real(url) else { return close() }
        if let reader, reader.url == real, reader.superview === web {
            if landed == real {
                // A reload: the pages stay, and one that never came is asked for again.
                if reader.failure != nil, fetch == nil { again(real) }
            } else {
                // Up since the file started to arrive: its page is under it now.
                landed = real
                if let document = reader.document { retitle(document) }
            }
            return
        }
        close(keeping: real)
        landed = real
        raise(real, over: web)
    }

    private func raise(_ real: URL, over web: WKWebView) {
        guard let tab else { return }
        let reader = PDFReader(url: real, name: PDFAddress.name(for: real))
        reader.frame = web.bounds
        reader.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        reader.turned = { [weak self] page, count in self?.turned(real, page, count) }
        reader.followed = { [weak tab] in tab?.load($0) }
        reader.retry = { [weak self] in self?.again(real) }
        web.addSubview(reader)
        self.reader = reader
        find(real)
    }

    /// The web view is gone, and the reader with it.
    func slept() {
        close()
    }

    /// The reader as it looks, for the tab's card; nil when the tab's page
    /// isn't a PDF that's open.
    func picture(width: CGFloat) -> UIImage? {
        reader?.picture(width: width)
    }

    /// The open PDF's file, once it's here; nil when the page isn't one, or
    /// it never came.
    func ready() async -> URL? {
        guard reader != nil else { return nil }
        if let file { return file }
        return await withCheckedContinuation { waiting.append($0) }
    }

    // MARK: - the file

    private func close(keeping url: URL? = nil) {
        reader?.removeFromSuperview()
        reader = nil
        file = nil
        landed = nil
        tab?.note = nil
        answer(nil)
        if fetch?.url != url {
            fetch?.cancel()
            fetch = nil
        }
    }

    /// The one arriving, one read before, a saved page's copy, or the site.
    private func find(_ url: URL) {
        guard let tab else { return }
        if let fetch, fetch.url == url { return follow(fetch) }
        if let file = PDFFiles.file(for: url, secret: secret, in: tab.space), FileManager.default.fileExists(atPath: file.path) {
            return open(file, for: url)
        }
        if let kept = Offline.shared.copy(for: url), kept.copy.kind == .pdf {
            return open(kept.file, for: url, cached: false)
        }
        ask(url)
    }

    private func ask(_ url: URL) {
        guard let tab, let web = tab.web, let file = PDFFiles.file(for: url, secret: secret, in: tab.space) else {
            reader?.fail("The PDF didn't load.")
            return
        }
        let fetch = PDFFetch(url: url, file: file)
        self.fetch = fetch
        follow(fetch)
        web.startDownload(using: URLRequest(url: url)) { [weak fetch] download in
            guard let fetch else { return download.cancel(nil) }
            fetch.begin(download)
        }
    }

    private func follow(_ fetch: PDFFetch) {
        fetch.progressed = { [weak self, weak fetch] fraction in
            guard let self, self.fetch === fetch else { return }
            reader?.progress(fraction)
        }
        fetch.finished = { [weak self, weak fetch] result in
            guard let self, let fetch, self.fetch === fetch else { return }
            self.fetch = nil
            switch result {
            case .success(let file):
                if !secret { PDFFiles.trim() }
                open(file, for: fetch.url)
            case .failure(let error):
                guard reader?.url == fetch.url else { return }
                reader?.fail(Trouble.message(for: error) ?? "The PDF didn't load.")
                answer(nil)
            }
        }
        // Here already, before the reader was.
        if let result = fetch.result { fetch.finished(result) }
    }

    private func again(_ url: URL) {
        guard reader?.url == url else { return }
        reader?.wait()
        find(url)
    }

    /// `cached`: the file is the reader's own, to be asked for again if it's bad.
    private func open(_ file: URL, for url: URL, cached: Bool = true) {
        Task { [weak self] in
            let document = await PDFFiles.open(file)
            guard let self, let reader, reader.url == url else { return }
            guard let document else {
                // Not a PDF after all, whatever the site called it: gone, so
                // another go asks again.
                if cached { try? FileManager.default.removeItem(at: file) }
                reader.fail("This PDF couldn't be opened.")
                return answer(nil)
            }
            if document.isLocked {
                return reader.ask(for: document) { [weak self, weak reader] in
                    guard let self, let reader else { return }
                    reader.retry = { [weak self] in self?.again(url) }
                    Task { await self.show(document, in: reader, file: file, url: url) }
                }
            }
            await show(document, in: reader, file: file, url: url)
        }
    }

    private func show(_ document: PDFDocument, in reader: PDFReader, file: URL, url: URL) async {
        let page = await places.page(for: url)
        guard self.reader === reader else { return }
        PDFFiles.touch(file)
        self.file = file
        reader.show(document, at: page)
        if landed == url { retitle(document) }
        answer(file)
    }

    private func answer(_ file: URL?) {
        let asked = waiting
        waiting = []
        asked.forEach { $0.resume(returning: file) }
    }

    // MARK: - what the tab says

    /// The PDF's own title, when it has one worth saying, on the page under
    /// the reader: the tab, its card and history take it from there.
    private func retitle(_ document: PDFDocument) {
        guard let title = TabPDF.title(of: document),
              let json = try? JSONSerialization.data(withJSONObject: [title]),
              let list = String(data: json, encoding: .utf8) else { return }
        tab?.web?.evaluateJavaScript("document.title = \(list)[0]", in: nil, in: .page) { _ in }
    }

    /// Nil for none, and for the file names some software leaves there.
    static func title(of document: PDFDocument) -> String? {
        guard var title = document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String else { return nil }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.hasPrefix("Microsoft Word - ") { title.removeFirst("Microsoft Word - ".count) }
        let lower = title.lowercased()
        let endings = [".pdf", ".doc", ".docx", ".tex", ".dvi", ".indd", ".ps", ".ppt", ".pptx"]
        guard !title.isEmpty, lower != "untitled", !endings.contains(where: lower.hasSuffix) else { return nil }
        return title
    }

    private func turned(_ url: URL, _ page: Int, _ count: Int) {
        guard reader?.url == url else { return }
        tab?.note = PDFAddress.place(page: page + 1, of: count)
        places.remember(url, page: page)
    }

    // MARK: - the address's menu

    /// In place of a page's tools: find, and the PDF's pages and outline.
    var menu: UIMenu? {
        guard let reader, reader.document != nil else { return nil }
        let find = UIAction(title: "Find in PDF", image: UIImage(systemName: "doc.text.magnifyingglass")) { [weak reader] _ in
            reader?.findInteraction?.presentFindNavigator(showingReplace: false)
        }
        let pages = UIAction(title: "Pages", image: UIImage(systemName: "square.grid.2x2")) { [weak self] _ in
            self?.showContents()
        }
        return UIMenu(options: .displayInline, children: [find, pages])
    }

    func showContents() {
        guard let reader, let document = reader.document, let tab else { return }
        let bytes = file.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }
        PDFContents.present(document: document, title: tab.title.isEmpty ? PDFAddress.name(for: reader.url) : tab.title,
                            bytes: bytes, current: reader.page ?? 0, dark: secret) { [weak reader] in
            reader?.go(to: $0)
        }
    }
}

extension UIViewController {
    /// Whatever is presented over it, to present over in turn.
    var top: UIViewController {
        var top = self
        while let above = top.presentedViewController { top = above }
        return top
    }
}
