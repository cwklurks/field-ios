// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import Network
import os
import Testing
import UIKit
import WebKit
@testable import Field

/// Downloads through a real tab against pages on loopback: which loads
/// become files, where they land and under what name, and what the tab says.
@Suite(.serialized)
@MainActor struct DownloadsTests {
    static let usual = Downloads.shared.folder
    let temporary = FileManager.default.temporaryDirectory
        .appendingPathComponent("DownloadsTests-\(UUID().uuidString)", isDirectory: true)
    /// Where everyday files land, for the length of a test.
    var folder: URL { temporary.appendingPathComponent("Downloads", isDirectory: true) }
    let heard = Heard()

    init() {
        _ = Self.usual
        Downloads.shared.folder = folder
    }

    func clean() {
        Downloads.shared.folder = Self.usual
        try? FileManager.default.removeItem(at: temporary)
    }

    /// What the tab was told to say, and to offer.
    @MainActor final class Heard {
        var said: [String] = []
        var offers: [(text: String, offer: Toaster.Offer)] = []
    }

    /// A file marked to keep, one WebKit can't show, and a page that makes
    /// one of its own and clicks a `download` link to it.
    static func server() async throws -> PrivateServer {
        try await PrivateServer.start { path, _ in
            if path.hasPrefix("/report") {
                return .init(body: "the report", type: "application/pdf",
                             headers: ["Content-Disposition: attachment; filename=\"report.pdf\""])
            }
            if path.hasPrefix("/pack.zip") { return .init(body: "zipped", type: "application/zip") }
            if path.hasPrefix("/made") {
                return .init(body: """
                <!doctype html><title>made</title><body><script>
                const a = document.createElement("a");
                a.href = URL.createObjectURL(new Blob(["made here"], {type: "text/plain"}));
                a.download = "note.txt";
                document.body.appendChild(a);
                a.click();
                </script>
                """)
            }
            return .init(body: "<!doctype html><title>page</title><p>page</p>")
        }
    }

    func everydayTab() -> Tab {
        let tab = Tab(history: HistoryStore(directory: URL(filePath: "/dev/null"), seed: 0))
        tab.announce = { [heard] in heard.said.append($0) }
        tab.offer = { [heard] in heard.offers.append(($0, $1)) }
        return tab
    }

    func privateTab(in space: PrivateSpace) -> Tab {
        let tabs = space.open()
        tabs.announce = { [heard] in heard.said.append($0) }
        tabs.offer = { [heard] in heard.offers.append(($0, $1)) }
        return tabs.current
    }

    func open(_ url: URL, in tab: Tab) {
        tab.load(url)
        tab.build()
    }

    /// Waits until `done` says so, for up to `limit`.
    func wait(limit: Duration = .seconds(30), until done: () -> Bool) async throws -> Bool {
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end {
            if done() { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return done()
    }

    func text(_ file: URL) -> String? {
        try? String(contentsOf: file, encoding: .utf8)
    }

    // MARK: - what becomes a file

    @Test func anAttachmentLandsInTheFolderUnderItsName() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "report"), in: tab)
        let file = folder.appendingPathComponent("report.pdf")
        #expect(try await wait { heard.offers.count == 2 })
        #expect(text(file) == "the report")
        #expect(heard.offers.first?.text == "Downloading report.pdf…")
        #expect(heard.offers.first?.offer.title == "Cancel")
        #expect(heard.offers.last?.text == "Downloaded report.pdf.")
        #expect(heard.offers.last?.offer.title == "Open")
        #expect(heard.said.isEmpty)
    }

    /// WebKit fails the page that became the file ("frame load
    /// interrupted"); the tab hears it and says nothing.
    @Test func thePageThatBecameAFileIsNoFailure() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "page"), in: tab)
        #expect(try await wait { tab.title == "page" && !tab.isLoading })
        tab.load(server.url.appending(path: "report"))
        #expect(try await wait { heard.offers.count == 2 })
        #expect(try await wait { !tab.isLoading })
        try await Task.sleep(for: .milliseconds(200))
        #expect(tab.failure == nil)
        // The failure came, and was taken for the download's.
        #expect(!Downloads.shared.took(tab))
    }

    @Test func aSecondFileOfTheSameNameIsNumbered() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "report"), in: tab)
        #expect(try await wait { heard.offers.count == 2 })
        tab.load(server.url.appending(path: "report"))
        #expect(try await wait { heard.offers.count == 4 })
        #expect(text(folder.appendingPathComponent("report.pdf")) == "the report")
        #expect(text(folder.appendingPathComponent("report 2.pdf")) == "the report")
        #expect(heard.offers.last?.text == "Downloaded report 2.pdf.")
    }

    @Test func whatWebKitCantShowIsDownloaded() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "pack.zip"), in: tab)
        #expect(try await wait { heard.offers.count == 2 })
        #expect(text(folder.appendingPathComponent("pack.zip")) == "zipped")
        try await Task.sleep(for: .milliseconds(200))
        #expect(tab.failure == nil)
    }

    /// A page that makes a file itself and clicks a link to it: the blob
    /// is saved under the link's name, and the page stays.
    @Test func aDownloadLinkSavesABlob() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "made"), in: tab)
        #expect(try await wait { heard.offers.count == 2 })
        #expect(text(folder.appendingPathComponent("note.txt")) == "made here")
        try await Task.sleep(for: .milliseconds(200))
        #expect(tab.failure == nil)
        #expect(tab.title == "made")
    }

    // MARK: - what goes wrong

    @Test func aFileThatStopsArrivingSaysSoAndLeavesNothing() async throws {
        defer { clean() }
        let server = try await HalfServer.start()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "cut"), in: tab)
        #expect(try await wait { !heard.said.isEmpty })
        #expect(heard.said == ["Couldn't download big.bin."])
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("big.bin").path))
    }

    @Test func cancelStopsItQuietlyAndLeavesNothing() async throws {
        defer { clean() }
        let server = try await HalfServer.start()
        defer { server.stop() }
        let tab = everydayTab()
        open(server.url.appending(path: "held"), in: tab)
        let file = folder.appendingPathComponent("big.bin")
        #expect(try await wait { FileManager.default.fileExists(atPath: file.path) })
        let cancel = try #require(heard.offers.first)
        #expect(cancel.text == "Downloading big.bin…")
        cancel.offer.perform()
        #expect(try await wait { !FileManager.default.fileExists(atPath: file.path) })
        try await Task.sleep(for: .milliseconds(300))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(heard.said.isEmpty)
        #expect(heard.offers.count == 1)
    }

    @Test func aFolderThatCantBeMadeSaysSo() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        // A file where the folder would go.
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        try Data("in the way".utf8).write(to: folder)
        let tab = everydayTab()
        open(server.url.appending(path: "report"), in: tab)
        #expect(try await wait { !heard.said.isEmpty })
        #expect(heard.said == ["Couldn't download report.pdf."])
        #expect(heard.offers.isEmpty)
    }

    // MARK: - Private

    /// A private tab's file lands in Private's folder, never the everyday
    /// one, and goes with the wipe. With its page not on screen (no window
    /// here), the toast says neither its name nor how to open it.
    @Test func aPrivateFileStaysInPrivateAndGoesWithTheWipe() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let space = PrivateSpace(temporary: temporary.appendingPathComponent("tmp", isDirectory: true))
        let tab = privateTab(in: space)
        open(server.url.appending(path: "report"), in: tab)
        #expect(try await wait { !heard.said.isEmpty })
        let file = try #require(space.files?.downloads).appendingPathComponent("report.pdf")
        #expect(text(file) == "the report")
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(heard.said == ["A private download finished."])
        #expect(heard.offers.isEmpty)

        await space.wipe()
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(!FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
    }

    /// Over its own page a private file is named and offered like any
    /// other. With the page off to the side, where Private sits while the
    /// everyday tabs show, it isn't.
    @Test func aPrivateFileIsNamedOnlyOverItsOwnPage() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let space = PrivateSpace(temporary: temporary.appendingPathComponent("tmp", isDirectory: true))
        let tab = privateTab(in: space)
        open(server.url.appending(path: "page"), in: tab)
        let web = try #require(tab.web)
        // Never shown: a view in a hidden window still has it for a window.
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 320, height: 480)
        web.frame = window.bounds
        window.addSubview(web)
        #expect(try await wait { tab.title == "page" && !tab.isLoading })
        #expect(tab.onScreen)

        tab.load(server.url.appending(path: "report"))
        #expect(try await wait { heard.offers.count == 2 })
        #expect(heard.offers.first?.text == "Downloading report.pdf…")
        #expect(heard.offers.last?.text == "Downloaded report.pdf.")
        #expect(heard.offers.last?.offer.title == "Open")
        #expect(heard.said.isEmpty)

        web.frame.origin.x = window.bounds.width
        #expect(!tab.onScreen)
        tab.load(server.url.appending(path: "report"))
        #expect(try await wait { !heard.said.isEmpty })
        #expect(heard.said == ["A private download finished."])
        #expect(heard.offers.count == 2)
    }

    /// A private file still arriving when the session is wiped stops, goes
    /// with the rest, and isn't called a failure.
    @Test func aWipeStopsAPrivateFileOnItsWay() async throws {
        defer { clean() }
        let server = try await HalfServer.start()
        defer { server.stop() }
        let space = PrivateSpace(temporary: temporary.appendingPathComponent("tmp", isDirectory: true))
        let tab = privateTab(in: space)
        open(server.url.appending(path: "held"), in: tab)
        let file = try #require(space.files?.downloads).appendingPathComponent("big.bin")
        #expect(try await wait { FileManager.default.fileExists(atPath: file.path) })
        #expect(FileManager.default.fileExists(atPath: file.path))

        await space.wipe()
        try await Task.sleep(for: .milliseconds(300))
        #expect(!FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
        #expect(heard.said.isEmpty)
        #expect(heard.offers.isEmpty)
    }

    /// With nowhere private to put it, a private file fails: it never
    /// falls back to the everyday folder.
    @Test func aPrivateFileNeverLandsInTheEverydayFolder() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let blocked = temporary.appendingPathComponent("tmp")
        try Data("in the way".utf8).write(to: blocked)
        let space = PrivateSpace(temporary: blocked)
        let tab = privateTab(in: space)
        open(server.url.appending(path: "report"), in: tab)
        #expect(try await wait { !heard.said.isEmpty })
        #expect(heard.said == ["A private download didn't finish."])
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }
}

/// A file that never all arrives: the head promises more than is sent, and
/// then `/cut` drops the connection while anything else holds it open.
nonisolated final class HalfServer: Sendable {
    let url: URL
    private let listener: NWListener
    /// Every connection, so stop() can let go of the ones held open.
    private let held: OSAllocatedUnfairLock<[NWConnection]>

    private init(url: URL, listener: NWListener, held: OSAllocatedUnfairLock<[NWConnection]>) {
        self.url = url
        self.listener = listener
        self.held = held
    }

    func stop() {
        listener.cancel()
        held.withLock { $0 }.forEach { $0.cancel() }
    }

    private static let queue = DispatchQueue(label: "com.connork.field.tests.downloads")

    static func start() async throws -> HalfServer {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters)
        let held = OSAllocatedUnfairLock(initialState: [NWConnection]())
        listener.newConnectionHandler = { connection in
            held.withLock { $0.append(connection) }
            connection.start(queue: queue)
            receive(on: connection, buffer: Data())
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = OSAllocatedUnfairLock(initialState: false)
            listener.stateUpdateHandler = { state in
                let resume: Result<Void, Error>? = switch state {
                case .ready: .success(())
                case .failed(let error), .waiting(let error): .failure(error)
                default: nil
                }
                guard let resume, once.withLock({ done in defer { done = true }; return !done }) else { return }
                continuation.resume(with: resume)
            }
            listener.start(queue: queue)
        }
        return HalfServer(url: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!, listener: listener, held: held)
    }

    private static func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
            let buffer = buffer + (data ?? Data())
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                let path = head.split(separator: " ", maxSplits: 2).dropFirst().first.map(String.init) ?? "/"
                let lines = ["HTTP/1.1 200 OK", "Content-Type: application/octet-stream",
                             "Content-Disposition: attachment; filename=\"big.bin\"",
                             "Content-Length: 1000000", "Cache-Control: no-store", "Connection: close"]
                let out = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + Data(repeating: 0x41, count: 4096)
                connection.send(content: out, completion: .contentProcessed { _ in
                    guard path.hasPrefix("/cut") else { return }
                    // Once the download has had time to begin.
                    queue.asyncAfter(deadline: .now() + 0.5) { connection.cancel() }
                })
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                receive(on: connection, buffer: buffer)
            }
        }
    }
}
