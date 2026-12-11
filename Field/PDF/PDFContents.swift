// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import PDFKit
import SwiftUI
import UIKit

/// A PDF's pages, small, to jump to one; and its outline, when it has one,
/// to jump to a section. The page you're on is marked in both. One tap
/// goes there and closes it.
struct PDFContents: View {
    let document: PDFDocument
    let title: String
    let bytes: Int?
    /// The page on screen, counting from 0.
    let current: Int
    var go: (PDFDestination) -> Void
    var done: () -> Void

    @State private var part: Part
    private let sections: [Section]
    private let thumbs: PDFThumbs

    enum Part: Hashable { case pages, outline }

    /// A line of the outline: how deep it sits, and the page it leads to.
    struct Section: Identifiable {
        let id: Int
        let title: String
        let depth: Int
        let page: Int
        let destination: PDFDestination
    }

    init(document: PDFDocument, title: String, bytes: Int?, current: Int,
         go: @escaping (PDFDestination) -> Void, done: @escaping () -> Void) {
        self.document = document
        self.title = title
        self.bytes = bytes
        self.current = current
        self.go = go
        self.done = done
        sections = PDFContents.sections(of: document)
        thumbs = PDFThumbs(document: document)
        // A PDF with an outline opens on it: it says more than small pages do.
        _part = State(initialValue: sections.isEmpty ? .pages : .outline)
    }

    var body: some View {
        VStack(spacing: 14) {
            header
            if !sections.isEmpty {
                Segmented(options: [(Part.outline, "Outline"), (Part.pages, "Pages")], selection: $part)
                    .padding(.horizontal, 16)
            }
            ZStack {
                if part == .outline { outline } else { pages }
            }
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.ground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf.contents")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .ramp(.heading)
                    .lineLimit(2)
                Text(detail)
                    .ramp(.caption)
                    .foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("Done", action: done)
                .buttonStyle(.plain)
                .ramp(.row)
                .fontWeight(.medium)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
                .accessibilityIdentifier("pdf.contents.done")
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
    }

    /// "12 pages · 1.2 MB"
    private var detail: String {
        let count = document.pageCount
        let pages = count == 1 ? "1 page" : "\(count) pages"
        return bytes.map { "\(pages) · \(OfflineCopy.size($0))" } ?? pages
    }

    // MARK: - pages

    private var pages: some View {
        ScrollViewReader { track in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 150), spacing: 14)], spacing: 16) {
                    ForEach(0..<document.pageCount, id: \.self) { index in
                        PDFThumb(thumbs: thumbs, index: index, current: index == current) { open(page: index) }
                            .id(index)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            // Its row first, a little down, so no row above is cut in half.
            .onAppear { track.scrollTo(current, anchor: UnitPoint(x: 0.5, y: 0.03)) }
        }
        .accessibilityIdentifier("pdf.contents.pages")
    }

    private func open(page index: Int) {
        guard let page = document.page(at: index) else { return }
        go(PDFDestination(page: page, at: CGPoint(x: 0, y: page.bounds(for: .cropBox).maxY)))
        done()
    }

    // MARK: - outline

    private var outline: some View {
        // The section being read: the last one starting at or before this page.
        let reading = sections.last { $0.page <= current }?.id
        return ScrollViewReader { track in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(sections) { section in
                        Button {
                            go(section.destination)
                            done()
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(section.title)
                                    .ramp(section.depth == 0 ? .row : .tab)
                                    .fontWeight(section.id == reading ? .semibold : .regular)
                                    .foregroundStyle(section.depth == 0 || section.id == reading ? Palette.ink : Palette.ink.opacity(0.8))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text("\(section.page + 1)")
                                    .ramp(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(Palette.muted)
                            }
                            .padding(.leading, 12 + CGFloat(min(section.depth, 4)) * 16)
                            .padding(.trailing, 12)
                            .padding(.vertical, 11)
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(SavedPress())
                        .accessibilityAddTraits(section.id == reading ? .isSelected : [])
                        .id(section.id)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 24)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .onAppear { if let reading { track.scrollTo(reading, anchor: .center) } }
        }
        .accessibilityIdentifier("pdf.contents.outline")
    }

    /// The outline, flattened in reading order. Lines that lead nowhere in
    /// this document are left out.
    static func sections(of document: PDFDocument) -> [Section] {
        guard let root = document.outlineRoot else { return [] }
        var found: [Section] = []
        func walk(_ item: PDFOutline, depth: Int) {
            for index in 0..<item.numberOfChildren {
                guard let child = item.child(at: index) else { continue }
                let title = (child.label ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let destination = child.destination ?? (child.action as? PDFActionGoTo)?.destination
                if !title.isEmpty, let destination, let page = destination.page {
                    found.append(Section(id: found.count, title: title, depth: depth,
                                         page: document.index(for: page), destination: destination))
                }
                // Deep enough for any book; a loop in a broken file stops here.
                if depth < 8 { walk(child, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)
        return found
    }

    // MARK: - the sheet

    /// Over whatever is on top, half the screen to start with.
    static func present(document: PDFDocument, title: String, bytes: Int?, current: Int, dark: Bool,
                        go: @escaping (PDFDestination) -> Void) {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard let top = window?.rootViewController?.top else { return }
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(
            PDFContents(document: document, title: title, bytes: bytes, current: current, go: go) { [weak host] in
                host?.dismiss(animated: true)
            }
            .tint(Palette.ink)
            .dynamicTypeSize(...Ramp.cap)
        )
        host.view.backgroundColor = Palette.UI.ground
        // Private's own dark, over a private tab.
        if dark { host.overrideUserInterfaceStyle = .dark }
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        top.present(host, animated: true)
    }
}

/// One page, small, with its number under it.
private struct PDFThumb: View {
    let thumbs: PDFThumbs
    let index: Int
    let current: Bool
    let open: () -> Void

    @State private var image: UIImage?

    var body: some View {
        Button(action: open) {
            VStack(spacing: 6) {
                Color.white
                    .aspectRatio(thumbs.shape(index), contentMode: .fit)
                    .overlay {
                        if let image {
                            Image(uiImage: image).resizable().transition(.opacity)
                        }
                    }
                    .clipShape(.corner(5))
                    .overlay {
                        RoundedRectangle.corner(5)
                            .strokeBorder(current ? Palette.ink : Palette.hairline, lineWidth: current ? 2 : 1)
                    }
                Text("\(index + 1)")
                    .ramp(current ? .label : .caption)
                    .monospacedDigit()
                    .foregroundStyle(current ? Palette.ink : Palette.muted)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Page \(index + 1)")
        .accessibilityAddTraits(current ? .isSelected : [])
        .accessibilityIdentifier("pdf.page.\(index)")
        .task {
            guard image == nil else { return }
            let drawn = await thumbs.image(index)
            withAnimation(Motion.quick) { image = drawn }
        }
    }
}

/// The small pages, drawn off the main thread and kept while the sheet is up.
@MainActor final class PDFThumbs {
    private let document: PDFDocument
    private var drawn: [Int: UIImage] = [:]

    init(document: PDFDocument) {
        self.document = document
    }

    /// Width over height, for the page's place before it's drawn.
    func shape(_ index: Int) -> CGFloat {
        guard let page = document.page(at: index) else { return 0.77 }
        let box = page.bounds(for: .cropBox)
        let turned = page.rotation % 180 != 0
        let (width, height) = turned ? (box.height, box.width) : (box.width, box.height)
        return height > 0 ? width / height : 0.77
    }

    func image(_ index: Int) async -> UIImage? {
        if let image = drawn[index] { return image }
        guard let page = document.page(at: index) else { return nil }
        let carried = Carried(page: page)
        let width: CGFloat = 300
        let size = CGSize(width: width, height: width / max(shape(index), 0.1))
        let image = await Task.detached(priority: .userInitiated) {
            carried.page.thumbnail(of: size, for: .cropBox)
        }.value
        drawn[index] = image
        return image
    }

    /// A page on its way to be drawn; PDFKit draws pages on any thread.
    private nonisolated struct Carried: @unchecked Sendable {
        let page: PDFPage
    }
}
