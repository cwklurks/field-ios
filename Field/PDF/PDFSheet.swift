// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import PDFKit
import UIKit

/// A PDF that was downloaded, opened from Downloads: the same reader a PDF
/// on a page gets, in a sheet, with its name and page over it, find, its
/// pages and outline, and the share sheet, where Save to Files is.
@MainActor final class PDFSheet: UIViewController {
    private let file: URL
    private let secret: Bool
    let reader: PDFReader

    /// Nil for a file that isn't a PDF by its name: Quick Look has those.
    static func make(file: URL, secret: Bool) -> UIViewController? {
        guard file.pathExtension.lowercased() == "pdf" else { return nil }
        let sheet = UINavigationController(rootViewController: PDFSheet(file: file, secret: secret))
        sheet.view.tintColor = Palette.UI.ink
        // Private's own dark, over a private tab.
        if secret { sheet.overrideUserInterfaceStyle = .dark }
        return sheet
    }

    private init(file: URL, secret: Bool) {
        self.file = file
        self.secret = secret
        reader = PDFReader(url: file, name: PDFAddress.name(for: file))
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = PDFLook.ground
        view.tintColor = Palette.UI.ink
        reader.clearance = 0
        reader.frame = view.bounds
        reader.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(reader)

        // A solid bar: a white page under glass leaves the name hard to read in dark.
        let bar = UINavigationBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = PDFLook.ground
        bar.shadowColor = nil
        navigationItem.standardAppearance = bar
        navigationItem.scrollEdgeAppearance = bar
        navigationItem.compactAppearance = bar

        navigationItem.title = PDFAddress.name(for: file)
        navigationItem.largeTitleDisplayMode = .never
        // Field's ink, not the system's blue, as every other sheet's Done.
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "Done", primaryAction: UIAction(title: "Done") { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.leftBarButtonItem?.accessibilityIdentifier = "pdf.sheet.done"
        let share = UIBarButtonItem(systemItem: .action, primaryAction: UIAction { [weak self] _ in self?.share() })
        let tools = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: UIMenu(children: [
            UIAction(title: "Find in PDF", image: UIImage(systemName: "doc.text.magnifyingglass")) { [weak self] _ in
                self?.reader.findInteraction?.presentFindNavigator(showingReplace: false)
            },
            UIAction(title: "Pages", image: UIImage(systemName: "square.grid.2x2")) { [weak self] _ in self?.showContents() },
        ]))
        tools.accessibilityLabel = "More"
        tools.accessibilityIdentifier = "pdf.sheet.more"
        navigationItem.rightBarButtonItems = [tools, share]

        reader.turned = { [weak self] page, count in self?.turned(page, count) }
        reader.followed = { UIApplication.shared.open($0) }
        reader.retry = { [weak self] in self?.dismiss(animated: true) }
        open()
    }

    private func open() {
        Task { [weak self] in
            guard let self else { return }
            guard let document = await PDFFiles.open(file) else {
                return reader.fail("This PDF couldn't be opened.", action: "Done")
            }
            if document.isLocked {
                return reader.ask(for: document) { [weak self] in self?.show(document) }
            }
            show(document)
        }
    }

    private func show(_ document: PDFDocument) {
        Task {
            // A private file's place is nobody's to keep.
            let page = secret ? nil : await PDFPlaceStore.shared.page(for: file)
            if let title = TabPDF.title(of: document) { navigationItem.title = title }
            reader.show(document, at: page)
        }
    }

    private func turned(_ page: Int, _ count: Int) {
        navigationItem.subtitle = PDFAddress.place(page: page + 1, of: count)
        if !secret { PDFPlaceStore.shared.remember(file, page: page) }
    }

    private func share() {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceItem = navigationItem.rightBarButtonItems?.last
        present(sheet, animated: true)
    }

    private func showContents() {
        guard let document = reader.document else { return }
        let bytes = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize
        PDFContents.present(document: document, title: navigationItem.title ?? "", bytes: bytes,
                            current: reader.page ?? 0, dark: secret) { [weak reader] in reader?.go(to: $0) }
    }
}

extension PDFReader {
    /// A PDF with a password: asked for over the reader, and again if it's
    /// wrong. `opened` is called once the document is unlocked.
    func ask(for document: PDFDocument, then opened: @escaping () -> Void) {
        fail("This PDF is locked.", action: "Enter password")
        retry = { [weak self] in
            guard let top = self?.window?.rootViewController?.top else { return }
            let ask = UIAlertController(title: "Password", message: nil, preferredStyle: .alert)
            ask.addTextField { $0.isSecureTextEntry = true }
            ask.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            ask.addAction(UIAlertAction(title: "Open", style: .default) { [weak ask] _ in
                guard document.unlock(withPassword: ask?.textFields?.first?.text ?? "") else { return }
                opened()
            })
            top.present(ask, animated: true)
        }
    }
}
