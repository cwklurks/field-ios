// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Network
import PDFKit
import UIKit
import XCTest

/// Not a measurement: reading a PDF from a page and saving for offline, one
/// test each, with a picture at every step. With TEST_RUNNER_PDF_SHOTS set
/// to a folder the pictures are written there too, named for the look:
/// TEST_RUNNER_PDF_MODE is light or dark, TEST_RUNNER_PDF_TYPE a content
/// size category ("XXXL") for large type.
final class PDFSaveTour: XCTestCase {
    private var server: PaperServer!

    override func setUp() async throws {
        server = try await PaperServer.start()
    }

    override func tearDown() async throws {
        server?.stop()
    }

    private var mode: String { ProcessInfo.processInfo.environment["PDF_MODE"] ?? "light" }
    private var type: String? { ProcessInfo.processInfo.environment["PDF_TYPE"] }

    @MainActor private func launch(open url: URL) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-welcomed", "YES", "-bar.look", "glass", "-look", mode, "-FieldOpen", url.absoluteString]
        if let type { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(type)"] }
        app.launch()
        return app
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }

    @MainActor private func shot(_ name: String) {
        let picture = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: picture)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let folder = ProcessInfo.processInfo.environment["PDF_SHOTS"] else { return }
        let look = [mode, type?.lowercased()].compactMap { $0 }.joined(separator: "-")
        try? picture.pngRepresentation.write(to: URL(filePath: folder).appending(path: "\(look)-\(name).png"))
    }

    /// The address's long press, and one of its menu's items.
    @MainActor private func choose(_ item: String, in app: XCUIApplication, picture: String? = nil) async throws {
        try app.required("bar.address").press(forDuration: 0.8)
        try await pause(1)
        if let picture { shot(picture) }
        XCTAssert(app.buttons[item].waitForExistence(timeout: 3), "no \(item) in the address's menu")
        app.buttons[item].tap()
        try await pause(1.5)
    }

    /// A page, its link to a paper, the paper in the reader: scrolled, its
    /// outline and pages, a jump, find, Save, and how it looks in the grid
    /// and in Saved.
    @MainActor func testReader() async throws {
        let app = launch(open: server.url("/"))
        _ = try app.required("bar.address", timeout: 10)
        let link = app.links["Read the paper (PDF)"]
        XCTAssert(link.waitForExistence(timeout: 10), "no link to the paper")
        try await pause(1)
        shot("01-article")

        link.tap()
        try await pause(0.6)
        shot("01b-opening")
        XCTAssert(app.element("pdf.pages").waitForExistence(timeout: 15), "no reader")
        try await pause(2)
        shot("02-pdf")

        app.swipeUp()
        try await pause(0.3)
        app.swipeUp()
        try await pause(1.5)
        shot("03-scrolled")

        // The pill, back to the whole bar.
        try app.required("bar.address").tap()
        try await pause(1)
        try await choose("Pages", in: app, picture: "04-menu")
        XCTAssert(app.element("pdf.contents").waitForExistence(timeout: 3), "no contents")
        shot("05-outline")
        app.buttons["Pages"].firstMatch.tap()
        try await pause(1.5)
        shot("06-pages")
        app.element("pdf.page.8").tap()
        try await pause(1.5)
        shot("07-jumped")

        try await choose("Find in PDF", in: app)
        app.typeText("quiet")
        try await pause(1.5)
        shot("08-find")
        // The find bar's own way out, by where it is.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.604)).tap()
        try await pause(1)

        try await choose("Save", in: app)
        XCTAssert(app.element("savesheet.offline").waitForExistence(timeout: 5), "no offline note")
        try await pause(1)
        shot("09-saved")
        app.element("savesheet.done").tap()
        try await pause(1)

        try app.required("bar.tabs").tap()
        try await pause(1.5)
        shot("10-grid")
        try app.required("tabs.saved").tap()
        try await pause(1.5)
        shot("11-saved")
        try app.required("saved.filter.offline").tap()
        try await pause(1)
        shot("12-offline")
        app.element("saved.row.0").press(forDuration: 0.8)
        try await pause(1)
        shot("13-row-menu")
    }

    /// An article saved, and a paper; then the site gone, and both opened
    /// again from their copies.
    @MainActor func testOffline() async throws {
        var app = launch(open: server.url("/"))
        _ = try app.required("bar.address", timeout: 10)
        XCTAssert(app.links["Read the paper (PDF)"].waitForExistence(timeout: 10), "no article")
        try await pause(1.5)
        try await choose("Save", in: app)
        XCTAssert(app.element("savesheet.offline").waitForExistence(timeout: 8), "no offline note")
        try await pause(1)
        shot("20-article-saved")
        app.element("savesheet.done").tap()
        try await pause(1)

        app.links["Read the paper (PDF)"].tap()
        XCTAssert(app.element("pdf.pages").waitForExistence(timeout: 15), "no reader")
        try await pause(1.5)
        try await choose("Save", in: app)
        XCTAssert(app.element("savesheet.offline").waitForExistence(timeout: 8), "no offline note")
        app.element("savesheet.done").tap()
        try await pause(1)

        // The site goes, and the app starts again with nothing in memory.
        app.terminate()
        server.stop()
        try await pause(1)

        app = launch(open: server.url("/"))
        XCTAssert(app.links["Read the paper (PDF)"].waitForExistence(timeout: 20), "the article didn't open from its copy")
        shot("21-article-offline")
        try await pause(2.5)
        shot("22-article-offline-settled")

        app.terminate()
        app = launch(open: server.url("/paper.pdf"))
        XCTAssert(app.element("pdf.pages").waitForExistence(timeout: 20), "the paper didn't open from its copy")
        try await pause(2)
        shot("23-paper-offline")

        // What a page that was never saved says, for comparison.
        app.terminate()
        app = launch(open: server.url("/other"))
        _ = try app.required("bar.address", timeout: 10)
        try await pause(4)
        shot("24-unsaved-offline")

        // From Saved, with the site still gone: the copy, and a word on why.
        try app.required("bar.tabs").tap()
        try app.required("tabs.saved").tap()
        try await pause(1)
        app.staticTexts["Notes on quiet software"].firstMatch.tap()
        try await pause(0.9)
        shot("25-opened-from-saved")
        try await pause(0.6)
        shot("26-opened-from-saved-later")
        try await pause(2.5)
        shot("27-opened-from-saved-settled")
    }

    /// A paper handed over as a file to keep: Downloads has it, and Open
    /// shows it in the same reader.
    @MainActor func testDownloaded() async throws {
        let app = launch(open: server.url("/kept.pdf"))
        _ = try app.required("bar.address", timeout: 10)
        XCTAssert(app.buttons["Open"].waitForExistence(timeout: 15), "no Open on the toast")
        shot("30-downloaded")
        app.buttons["Open"].tap()
        XCTAssert(app.element("pdf.pages").waitForExistence(timeout: 10), "no reader")
        try await pause(2)
        shot("31-download-open")
        app.swipeUp()
        try await pause(1.5)
        shot("32-download-scrolled")
        try app.required("pdf.sheet.more").tap()
        try await pause(1)
        shot("33-download-menu")
    }
}

/// A page with a link to a paper, the paper, and the paper as a file to
/// keep, on loopback.
final class PaperServer: @unchecked Sendable {
    private let listener: NWListener
    private let port: UInt16
    private let paper: Data
    private static let queue = DispatchQueue(label: "com.connork.field.perftests.paper")

    private init(listener: NWListener, port: UInt16, paper: Data) {
        self.listener = listener
        self.port = port
        self.paper = paper
    }

    func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }

    func stop() { listener.cancel() }

    @MainActor static func start() async throws -> PaperServer {
        let paper = Paper.data()
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            receive(on: connection, buffer: Data(), paper: paper)
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            nonisolated(unsafe) var done = false
            listener.stateUpdateHandler = { state in
                guard !done else { return }
                switch state {
                case .ready: done = true; continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error): done = true; continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
        return PaperServer(listener: listener, port: port, paper: paper)
    }

    private static func receive(on connection: NWConnection, buffer: Data, paper: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
            let buffer = buffer + (data ?? Data())
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                let path = head.split(separator: " ", maxSplits: 2).dropFirst().first.map(String.init) ?? "/"
                var lines = ["HTTP/1.1 200 OK", "Cache-Control: no-store", "Connection: close"]
                let body: Data
                if path.hasPrefix("/paper.pdf") || path.hasPrefix("/kept.pdf") {
                    body = paper
                    lines.append("Content-Type: application/pdf")
                    if path.hasPrefix("/kept") { lines.append("Content-Disposition: attachment; filename=\"Quiet Software.pdf\"") }
                } else {
                    body = Data(Paper.article.utf8)
                    lines.append("Content-Type: text/html; charset=utf-8")
                }
                lines.append("Content-Length: \(body.count)")
                let out = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + body
                connection.send(content: out, completion: .contentProcessed { _ in connection.cancel() })
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                receive(on: connection, buffer: buffer, paper: paper)
            }
        }
    }
}

/// The tour's paper: twelve pages with headings, text, a figure and an
/// outline two levels deep, drawn here so nothing is fetched or shipped.
@MainActor enum Paper {
    static let title = "A Field Guide to Quiet Software"

    static let sections: [(title: String, parts: [String])] = [
        ("Introduction", ["What quiet means", "Who this is for"]),
        ("Method", ["Counting interruptions", "A week of notes"]),
        ("Findings", ["The bar that stays put", "Reading without a net"]),
        ("Discussion", ["What we would do again"]),
        ("References", []),
    ]

    static let words = """
    Quiet software does its work and then gets out of the way. It answers on the next frame, says one thing at a time, \
    and keeps what you gave it without being asked twice. We spent a season reading on phones, on trains and in rooms \
    with no signal at all, and wrote down each time the tool in our hands asked for attention it had not earned. \
    The notes that follow are those interruptions, counted, and what removing each one cost.
    """

    static var article: String {
        """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Notes on quiet software</title>
        <style>
        body { font: 18px/1.55 -apple-system, sans-serif; margin: 0; padding: 72px 22px 140px; color: #1c1c1e; background: #fbfaf7; }
        h1 { font: 700 30px/1.15 ui-serif, Georgia, serif; margin: 0 0 6px; }
        .by { color: #8a8a8e; font-size: 15px; margin-bottom: 26px; }
        a { color: #0b57d0; }
        .card { display: block; border: 1px solid #e3e1da; border-radius: 12px; padding: 14px 16px; margin: 22px 0; text-decoration: none; background: #fff; }
        @media (prefers-color-scheme: dark) { body { background: #151515; color: #ececec; } .card { background: #1f1f1f; border-color: #2c2c2c; } a { color: #8ab4f8; } }
        </style></head><body>
        <h1>Notes on quiet software</h1>
        <div class="by">The Field Journal · 8 min read</div>
        <p>\(words)</p>
        <a class="card" href="/paper.pdf">Read the paper (PDF)</a>
        <p>\(words)</p><p>\(words)</p><p>\(words)</p>
        </body></html>
        """
    }

    static func data() -> Data {
        let size = CGSize(width: 612, height: 792)
        let pages = 12
        // Where each section and part starts, a page each in order.
        var starts: [(section: Int, part: Int?, page: Int)] = []
        var page = 0
        for (index, section) in sections.enumerated() {
            starts.append((index, nil, page))
            for part in section.parts.indices {
                starts.append((index, part, page))
                page += 1
            }
            if section.parts.isEmpty { page += 1 }
        }
        // The outline goes in as the file is drawn: PDFKit doesn't write
        // one it was given afterwards.
        var outline: [[CFString: Any]] = []
        for start in starts {
            var item: [CFString: Any] = [kCGPDFOutlineDestination: start.page + 1]
            if let part = start.part, !outline.isEmpty {
                item[kCGPDFOutlineTitle] = sections[start.section].parts[part]
                var section = outline.removeLast()
                section[kCGPDFOutlineChildren] = (section[kCGPDFOutlineChildren] as? [[CFString: Any]] ?? []) + [item]
                outline.append(section)
            } else {
                item[kCGPDFOutlineTitle] = sections[start.section].title
                outline.append(item)
            }
        }
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title]
        return UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: size), format: format).pdfData { context in
            for index in 0..<pages {
                context.beginPage()
                draw(page: index, of: pages, heading: starts.last { $0.page == index && $0.part != nil } ?? starts.last { $0.page == index })
            }
            CGPDFContextSetOutline(context.cgContext, [kCGPDFOutlineChildren: outline] as CFDictionary)
        }
    }

    private static func draw(page: Int, of pages: Int, heading: (section: Int, part: Int?, page: Int)?) {
        let serif = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body).withDesign(.serif)!
        let ink = UIColor(white: 0.1, alpha: 1)
        var y: CGFloat = 72
        func write(_ text: String, size: CGFloat, bold: Bool = false, colour: UIColor = ink, after: CGFloat = 14) {
            let font = UIFont(descriptor: bold ? serif.withSymbolicTraits(.traitBold)! : serif, size: size)
            let style = NSMutableParagraphStyle()
            style.lineSpacing = size * 0.32
            let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: colour, .paragraphStyle: style])
            let box = string.boundingRect(with: CGSize(width: 468, height: 2000), options: [.usesLineFragmentOrigin], context: nil)
            string.draw(with: CGRect(x: 72, y: y, width: 468, height: box.height), options: [.usesLineFragmentOrigin], context: nil)
            y += ceil(box.height) + after
        }
        if page == 0 {
            y = 120
            write(title, size: 30, bold: true, after: 10)
            write("The Field Journal, Volume 3", size: 13, colour: .gray, after: 34)
        }
        if let heading {
            if heading.part == nil || heading.part == 0 {
                write("\(heading.section + 1)  \(sections[heading.section].title)", size: 21, bold: true, after: 12)
            }
            if let part = heading.part {
                write("\(heading.section + 1).\(part + 1)  \(sections[heading.section].parts[part])", size: 15, bold: true, after: 10)
            }
        }
        write(words, size: 12.5)
        if page % 3 == 1 {
            // A figure: bars in colour, to see what dark does to pictures.
            let colours: [UIColor] = [.systemTeal, .systemIndigo, .systemOrange, .systemPink, .systemGreen]
            for (index, colour) in colours.enumerated() {
                let height = CGFloat(40 + (index * 37 + page * 11) % 90)
                colour.setFill()
                UIBezierPath(roundedRect: CGRect(x: 96 + CGFloat(index) * 84, y: y + 130 - height, width: 60, height: height), cornerRadius: 6).fill()
            }
            y += 146
            write("Figure \(page / 3 + 1). Interruptions a day, by kind.", size: 10.5, colour: .gray, after: 18)
        }
        while y < 560 { write(words, size: 12.5) }
        let number = NSAttributedString(string: "\(page + 1)", attributes: [.font: UIFont(descriptor: serif, size: 10.5), .foregroundColor: UIColor.gray])
        number.draw(at: CGPoint(x: 306 - number.size().width / 2, y: 744))
    }
}
