// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import Foundation
import os
import PDFKit
import Testing
import UIKit
import WebKit
@testable import Field

/// PDFs through a real tab against loopback: one a page shows opens in
/// Field's reader under its own address, with back and forward as for any
/// page, and on the page it was left on; one handed over to keep is still a
/// download, and opens in the same reader from there.
@Suite(.serialized, .timeLimit(.minutes(3)))
@MainActor struct PDFReaderTests {
    static let usualFolder = PDFFiles.folder
    static let usualPlaces = PDFPlaceStore.shared
    static let usualDownloads = Downloads.shared.folder
    let temporary = FileManager.default.temporaryDirectory
        .appendingPathComponent("PDFReaderTests-\(UUID().uuidString)", isDirectory: true)
    let heard = Heard()

    init() {
        _ = (Self.usualFolder, Self.usualPlaces, Self.usualDownloads)
        PDFFiles.folder = temporary.appendingPathComponent("PDF", isDirectory: true)
        PDFPlaceStore.shared = PDFPlaceStore(file: temporary.appendingPathComponent("pdf-places.json"))
        Downloads.shared.folder = temporary.appendingPathComponent("Downloads", isDirectory: true)
    }

    func clean() {
        PDFFiles.folder = Self.usualFolder
        PDFPlaceStore.shared = Self.usualPlaces
        Downloads.shared.folder = Self.usualDownloads
        try? FileManager.default.removeItem(at: temporary)
    }

    @MainActor final class Heard {
        var said: [String] = []
        var offers: [(text: String, offer: Toaster.Offer)] = []
    }

    /// A page linking to a five-page paper, the paper itself, the paper as
    /// a file to keep, and something that only calls itself a PDF. `asked`
    /// counts how often the paper was asked for.
    static func server(asked: OSAllocatedUnfairLock<Int> = .init(initialState: 0)) async throws -> PrivateServer {
        try await PrivateServer.start { path, _ in
            if path.hasPrefix("/paper.pdf") {
                asked.withLock { $0 += 1 }
                return .init(body: PDFFixture.paper(), type: "application/pdf")
            }
            if path.hasPrefix("/kept") {
                return .init(body: PDFFixture.paper(), type: "application/pdf",
                             headers: ["Content-Disposition: attachment; filename=\"kept.pdf\""])
            }
            if path.hasPrefix("/broken.pdf") { return .init(body: "not a pdf at all", type: "application/pdf") }
            return .init(body: "<!doctype html><title>index</title><a id=paper href=\"/paper.pdf\">The paper</a>")
        }
    }

    func everydayTab() -> Tab {
        let tab = Tab(history: HistoryStore(directory: URL(filePath: "/dev/null"), seed: 0))
        tab.announce = { [heard] in heard.said.append($0) }
        tab.offer = { [heard] in heard.offers.append(($0, $1)) }
        return tab
    }

    /// The web view is given a phone's size: the reader lies over it.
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

    /// The open document, once the reader's own page is the tab's.
    func read(_ tab: Tab) -> PDFDocument? {
        guard PDFAddress.isInner(tab.web?.backForwardList.currentItem?.url) else { return nil }
        return tab.pdf.reader?.document
    }

    // MARK: - opening

    @Test func aPDFOnAPageOpensInTheReaderUnderItsOwnAddress() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        let paper = server.url.appending(path: "paper.pdf")
        open(paper, in: tab)
        #expect(try await wait { read(tab) != nil })
        #expect(read(tab)?.pageCount == 5)
        // The bar, Saved and history know it by the PDF's address.
        #expect(tab.url == paper)
        #expect(PDFAddress.isInner(tab.web?.url))
        #expect(tab.failure == nil)
        // The PDF's own title, and where you are in it.
        #expect(try await wait { tab.title == "Field Test Paper" })
        #expect(try await wait { tab.note == "1 of 5" })
        // Read, not downloaded: nothing said, nothing in Downloads.
        #expect(heard.said.isEmpty)
        #expect(heard.offers.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: Downloads.shared.folder.path))
    }

    @Test func itsTextCanBeFound() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "paper.pdf"), in: tab)
        #expect(try await wait { read(tab) != nil })
        let document = try #require(read(tab))
        let found = document.findString("charlie", withOptions: .caseInsensitive)
        #expect(found.count == 1)
        #expect(found.first?.pages.first.map(document.index(for:)) == 2)
        #expect(tab.pdf.reader?.findInteraction != nil)
        #expect(tab.pdf.menu != nil)
    }

    @Test func backLeavesItAndForwardReturnsWithoutAskingAgain() async throws {
        defer { clean() }
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let server = try await Self.server(asked: asked)
        defer { server.stop() }
        let tab = everydayTab()
        var finished = 0
        tab.finished = { _ in finished += 1 }
        open(server.url, in: tab)
        #expect(try await wait { finished == 1 })
        _ = try? await tab.web?.evaluateJavaScript("document.getElementById('paper').click()")
        #expect(try await wait { read(tab) != nil })
        #expect(tab.canGoBack)
        #expect(tab.url == server.url.appending(path: "paper.pdf"))

        tab.web?.goBack()
        #expect(try await wait { tab.pdf.reader == nil && tab.url == server.url })
        #expect(tab.note == nil)

        tab.web?.goForward()
        #expect(try await wait { read(tab) != nil })
        #expect(read(tab)?.pageCount == 5)
        #expect(tab.url == server.url.appending(path: "paper.pdf"))
        // The file was kept from the first time.
        #expect(asked.withLock { $0 } == 1)
    }

    @Test func aFileThatIsNoPDFSaysSoInThePagesPlace() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "broken.pdf"), in: tab)
        #expect(try await wait { tab.pdf.reader?.failure != nil })
        #expect(tab.pdf.reader?.failure == "This PDF couldn't be opened.")
        #expect(read(tab) == nil)
        // Nothing is left to be found the next time.
        let left = (try? FileManager.default.contentsOfDirectory(atPath: PDFFiles.folder.path)) ?? []
        #expect(left.isEmpty)
    }

    // MARK: - the page it was left on

    @Test func itOpensOnThePageItWasLeftOn() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let paper = server.url.appending(path: "paper.pdf")
        let first = everydayTab()
        open(paper, in: first)
        #expect(try await wait { read(first) != nil })
        first.pdf.reader?.go(to: 3)
        #expect(try await wait { first.note == "4 of 5" })
        #expect(await PDFPlaceStore.shared.page(for: paper) == 3)

        // Another tab, later.
        let second = everydayTab()
        open(paper, in: second)
        #expect(try await wait { read(second) != nil })
        #expect(try await wait { second.pdf.reader?.page == 3 })
        #expect(second.note == "4 of 5")
    }

    @Test func aTabThatSleptWakesOnItsPDFAndItsPage() async throws {
        defer { clean() }
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let server = try await Self.server(asked: asked)
        defer { server.stop() }
        let paper = server.url.appending(path: "paper.pdf")
        let tab = everydayTab()
        open(paper, in: tab)
        #expect(try await wait { read(tab) != nil })
        tab.pdf.reader?.go(to: 2)
        #expect(try await wait { tab.note == "3 of 5" })

        tab.sleep()
        #expect(tab.pdf.reader == nil)
        #expect(tab.url == paper)
        tab.build()
        tab.web?.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        #expect(try await wait { read(tab) != nil })
        #expect(try await wait { tab.pdf.reader?.page == 2 })
        #expect(tab.url == paper)
        #expect(asked.withLock { $0 } == 1)
    }

    // MARK: - Private

    @Test func aPrivateTabsPDFStaysInPrivateAndGoesWithIt() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let paper = server.url.appending(path: "paper.pdf")
        let space = PrivateSpace(temporary: temporary.appendingPathComponent("tmp", isDirectory: true))
        let tabs = space.open()
        let tab = tabs.current
        open(paper, in: tab)
        #expect(try await wait { read(tab) != nil })
        tab.pdf.reader?.go(to: 3)
        #expect(try await wait { tab.note == "4 of 5" })

        // The file is in Private's own folder, and nowhere else.
        let file = try #require(tab.pdf.file)
        let folder = try #require(space.files?.downloads)
        #expect(file.path.hasPrefix(folder.path))
        #expect(!FileManager.default.fileExists(atPath: PDFFiles.folder.path))
        // Nor is its page remembered outside the tab.
        #expect(await PDFPlaceStore.shared.page(for: paper) == nil)

        await space.wipe()
        #expect(try await wait { !FileManager.default.fileExists(atPath: file.path) })
    }

    // MARK: - one handed over to keep

    @Test func anAttachmentIsStillADownloadAndOpensInTheSameReader() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "kept"), in: tab)
        #expect(try await wait { heard.offers.last?.text == "Downloaded kept.pdf." })
        #expect(tab.pdf.reader == nil)
        let file = Downloads.shared.folder.appendingPathComponent("kept.pdf")
        #expect(FileManager.default.fileExists(atPath: file.path))

        // What Open shows for it.
        let shown = try #require(PDFSheet.make(file: file, secret: false) as? UINavigationController)
        let sheet = try #require(shown.viewControllers.first as? PDFSheet)
        sheet.loadViewIfNeeded()
        sheet.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        #expect(try await wait { sheet.reader.document != nil })
        #expect(sheet.reader.document?.pageCount == 5)
        #expect(try await wait { sheet.navigationItem.title == "Field Test Paper" })

        // And it too opens where it was left.
        sheet.reader.go(to: 4)
        #expect(try await wait { sheet.navigationItem.subtitle == "5 of 5" })
        let again = try #require((PDFSheet.make(file: file, secret: false) as? UINavigationController)?.viewControllers.first as? PDFSheet)
        again.loadViewIfNeeded()
        again.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        #expect(try await wait { again.reader.page == 4 })

        // Anything else is Quick Look's.
        #expect(PDFSheet.make(file: Downloads.shared.folder.appendingPathComponent("notes.txt"), secret: false) == nil)
    }
}
