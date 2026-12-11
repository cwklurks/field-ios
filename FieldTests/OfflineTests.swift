// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import Foundation
import PDFKit
import Testing
import UIKit
import WebKit
@testable import Field

/// Saved pages' copies, through real tabs against loopback: a page and a
/// PDF are saved, the server goes, and both still open; a saved page that
/// goes takes its copy with it; nothing is copied that wasn't asked for.
@Suite(.serialized, .timeLimit(.minutes(3)))
@MainActor struct OfflineTests {
    static let usualFolder = Offline.shared.folder
    static let usualPDFs = PDFFiles.folder
    static let usualPlaces = PDFPlaceStore.shared
    let temporary = FileManager.default.temporaryDirectory
        .appendingPathComponent("OfflineTests-\(UUID().uuidString)", isDirectory: true)
    let store: SavedStore
    let heard = Heard()

    init() async {
        _ = (Self.usualFolder, Self.usualPDFs, Self.usualPlaces)
        store = SavedStore(directory: temporary.appendingPathComponent("saved", isDirectory: true), wait: .milliseconds(10), seed: 0)
        await store.load()
        Offline.shared.folder = temporary.appendingPathComponent("Offline", isDirectory: true)
        Offline.shared.saved = store
        PDFFiles.folder = temporary.appendingPathComponent("PDF", isDirectory: true)
        PDFPlaceStore.shared = PDFPlaceStore(file: nil)
    }

    func clean() {
        Offline.shared.remove(Set(Offline.shared.shelf.copies.keys).union(Offline.shared.declined))
        Offline.shared.saved = nil
        Offline.shared.folder = Self.usualFolder
        PDFFiles.folder = Self.usualPDFs
        PDFPlaceStore.shared = Self.usualPlaces
        try? FileManager.default.removeItem(at: temporary)
    }

    @MainActor final class Heard {
        var said: [String] = []
    }

    static func server() async throws -> PrivateServer {
        try await PrivateServer.start { path, _ in
            if path.hasPrefix("/paper.pdf") { return .init(body: PDFFixture.paper(), type: "application/pdf") }
            if path.hasPrefix("/style.css") { return .init(body: "p { letter-spacing: 3px }", type: "text/css") }
            return .init(body: """
            <!doctype html><title>An article</title><link rel=stylesheet href="/style.css">
            <p id=words>the words of the article</p>
            """)
        }
    }

    func tab(in space: PrivateSpace? = nil) -> (Tab, Finished) {
        let tab = space.map { $0.open().current } ?? Tab(history: HistoryStore(directory: URL(filePath: "/dev/null"), seed: 0))
        let finished = Finished()
        tab.finished = { _ in finished.count += 1 }
        tab.announce = { [heard] in heard.said.append($0) }
        return (tab, finished)
    }

    @MainActor final class Finished {
        var count = 0
    }

    func open(_ url: URL, in tab: Tab) {
        tab.load(url)
        tab.build()
        tab.web?.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
    }

    func wait(limit: Duration = .seconds(30), until done: () -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end {
            if done() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return done()
    }

    /// What the page in the tab says, and how its paragraph is spaced: the
    /// stylesheet came too, or it didn't.
    func words(_ tab: Tab) async -> String? {
        try? await tab.web?.evaluateJavaScript("""
        (() => { const p = document.getElementById('words');
          return p ? p.textContent + ' / ' + getComputedStyle(p).letterSpacing : null })()
        """) as? String
    }

    func exists(_ copy: OfflineCopy?) -> Bool {
        copy.map { FileManager.default.fileExists(atPath: Offline.shared.file(for: $0).path) } ?? false
    }

    // MARK: - a page

    @Test func aSavedPageOpensWithTheSiteGone() async throws {
        defer { clean() }
        let server = try await Self.server()
        let article = server.url.appending(path: "article")
        let (reading, finished) = tab()
        open(article, in: reading)
        #expect(try await wait { finished.count == 1 })
        let page = try #require(store.save(article, title: reading.title))
        let copy = try #require(await Offline.shared.keep(reading, for: page))
        #expect(copy.kind == .page)
        #expect(copy.bytes > 0)
        #expect(exists(copy))
        #expect(Offline.shared.shelf.has(page.id))
        #expect(Offline.shared.copy(for: article)?.copy == copy)

        server.stop()
        let (later, _) = tab()
        open(article, in: later)
        #expect(try await wait(limit: .seconds(60)) { heard.said == [TabCopy.said] })
        var shown: String?
        for _ in 0..<100 where shown == nil {
            shown = await words(later)
            if shown == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        // The words, and the stylesheet that came with them.
        #expect(shown == "the words of the article / 3px")
        #expect(later.url == article)
        #expect(later.failure == nil)
        #expect(later.title == "An article")
    }

    @Test func aSavedPageWithNoCopyGetsOneWhenNextOpened() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let article = server.url.appending(path: "article")
        let page = try #require(store.save(article, title: "An article"))
        let (reading, finished) = tab()
        open(article, in: reading)
        #expect(try await wait { finished.count == 1 })
        // What the browser does as an everyday tab's page finishes.
        Offline.shared.keepIfSaved(reading)
        #expect(try await wait { Offline.shared.shelf.has(page.id) })
        #expect(exists(Offline.shared.shelf.copy(for: page.id)))
        // A page that isn't saved is left alone.
        let (other, done) = tab()
        open(server.url.appending(path: "other"), in: other)
        #expect(try await wait { done.count == 1 })
        Offline.shared.keepIfSaved(other)
        try await Task.sleep(for: .milliseconds(300))
        #expect(Offline.shared.shelf.count == 1)
    }

    @Test func aPageWithNoCopyStillFailsAsItDid() async throws {
        defer { clean() }
        let server = try await Self.server()
        let article = server.url.appending(path: "article")
        _ = try #require(store.save(article, title: "An article"))
        server.stop()
        let (later, _) = tab()
        open(article, in: later)
        #expect(try await wait(limit: .seconds(60)) { later.failure != nil })
        #expect(heard.said.isEmpty)
    }

    @Test func theCopyIsShownWhenAskedForWithTheSiteStillThere() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let article = server.url.appending(path: "article")
        let (reading, finished) = tab()
        open(article, in: reading)
        #expect(try await wait { finished.count == 1 })
        let page = try #require(store.save(article, title: reading.title))
        _ = try #require(await Offline.shared.keep(reading, for: page))

        // Saved's "Open Offline Copy".
        Offline.shared.prefer(page.id)
        let (later, again) = tab()
        open(article, in: later)
        #expect(try await wait { again.count == 1 })
        #expect(await words(later) == "the words of the article / 3px")
        #expect(later.url == article)
        // It was asked for, so there's nothing to explain.
        #expect(heard.said.isEmpty)
        // Asked once: the next load is the site's.
        #expect(!Offline.shared.took(page.id))
    }

    // MARK: - a PDF

    @Test func aSavedPDFOpensWithTheSiteGone() async throws {
        defer { clean() }
        let server = try await Self.server()
        let paper = server.url.appending(path: "paper.pdf")
        let (reading, _) = tab()
        open(paper, in: reading)
        #expect(try await wait { reading.pdf.reader?.document != nil })
        let page = try #require(store.save(paper, title: reading.title))
        let copy = try #require(await Offline.shared.keep(reading, for: page))
        #expect(copy.kind == .pdf)
        #expect(copy.bytes == PDFFixture.paper().utf8.count)
        #expect(exists(copy))

        // The site goes, and so does what the reader had kept for itself.
        server.stop()
        await PDFFiles.clear()
        let (later, _) = tab()
        open(paper, in: later)
        #expect(try await wait(limit: .seconds(60)) { later.pdf.reader?.document != nil })
        #expect(later.pdf.reader?.document?.pageCount == 5)
        #expect(later.url == paper)
        #expect(later.failure == nil)
        #expect(later.pdf.file == Offline.shared.file(for: copy))
    }

    // MARK: - going

    @Test func aSavedPageThatGoesTakesItsCopy() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let article = server.url.appending(path: "article")
        let (reading, finished) = tab()
        open(article, in: reading)
        #expect(try await wait { finished.count == 1 })
        let page = try #require(store.save(article, title: reading.title))
        let copy = try #require(await Offline.shared.keep(reading, for: page))
        #expect(exists(copy))

        store.remove(page.id)
        #expect(!Offline.shared.shelf.has(page.id))
        #expect(try await wait { !exists(copy) })
        #expect(Offline.shared.copy(for: article) == nil)
    }

    @Test func removingACopyLeavesThePageSaved() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let article = server.url.appending(path: "article")
        let (reading, finished) = tab()
        open(article, in: reading)
        #expect(try await wait { finished.count == 1 })
        let page = try #require(store.save(article, title: reading.title))
        let copy = try #require(await Offline.shared.keep(reading, for: page))

        Offline.shared.removeCopies(of: [page.id])
        #expect(try await wait { !exists(copy) })
        #expect(store.contains(article))
        #expect(Offline.shared.shelf.bytes == 0)

        // Nor does it come back by itself the next time the page is open.
        Offline.shared.keepIfSaved(reading)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!Offline.shared.shelf.has(page.id))
        // A new launch knows it was removed.
        let fresh = Offline()
        fresh.folder = Offline.shared.folder
        await fresh.load(for: store)
        #expect(fresh.declined == [page.id])

        // Asked for again, it's made, and said.
        Offline.shared.want(page.id)
        Offline.shared.keepIfSaved(reading)
        #expect(try await wait { Offline.shared.shelf.has(page.id) })
        #expect(try await wait { heard.said == [Offline.said] })
        #expect(Offline.shared.declined.isEmpty)
    }

    @Test func theFolderIsTheListAndStrayCopiesGo() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let article = server.url.appending(path: "article")
        let (reading, finished) = tab()
        open(article, in: reading)
        #expect(try await wait { finished.count == 1 })
        let page = try #require(store.save(article, title: reading.title))
        let copy = try #require(await Offline.shared.keep(reading, for: page))
        // A copy whose saved page is long gone.
        let stray = OfflineCopy(id: UUID(), kind: .page, bytes: 5)
        try Data("stray".utf8).write(to: Offline.shared.file(for: stray))

        // A new launch reads the folder.
        let fresh = Offline()
        fresh.folder = Offline.shared.folder
        await fresh.load(for: store)
        #expect(fresh.shelf.copy(for: page.id) == copy)
        #expect(fresh.shelf.count == 1)
        #expect(try await wait { !FileManager.default.fileExists(atPath: Offline.shared.file(for: stray).path) })
        #expect(exists(copy))
    }

    // MARK: - Private

    /// Private's rule for Save is the one it had: saving is your own doing,
    /// and what you save leaves Private. Nothing else does.
    @Test func aPrivateTabsPageIsCopiedOnlyWhenSaved() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let article = server.url.appending(path: "article")
        // Saved already, from an everyday tab, with no copy yet.
        let page = try #require(store.save(article, title: "An article"))
        let space = PrivateSpace(temporary: temporary.appendingPathComponent("tmp", isDirectory: true))
        let (secret, finished) = tab(in: space)
        open(article, in: secret)
        #expect(try await wait { finished.count == 1 })
        // Reading it in Private keeps nothing, as reading it elsewhere would.
        Offline.shared.keepIfSaved(secret)
        try await Task.sleep(for: .milliseconds(400))
        #expect(Offline.shared.shelf.count == 0)
        #expect(Offline.shared.keeping.isEmpty)

        // Save, from Private's own menu, does.
        let copy = try #require(await Offline.shared.keep(secret, for: page))
        #expect(exists(copy))
        await space.wipe()
        #expect(exists(copy))
    }
}
