import Foundation
import Network
import XCTest

/// Not a measurement: the long-press menu's link check on each kind of page,
/// for looking at. Pages are served on loopback; each link is long-pressed,
/// and the menu photographed once the verdict is in. SHOTS names a folder
/// to write the pictures to as well; CRITIC_MODE picks light or dark.
final class LinkCheckTour: XCTestCase {
    private var server: TourServer!

    override func setUp() async throws {
        server = try await TourServer.start()
    }

    override func tearDown() async throws {
        server?.stop()
    }

    private var mode: String { ProcessInfo.processInfo.environment["CRITIC_MODE"] ?? "light" }

    @MainActor private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-welcomed", "YES", "-bar.look", "glass", "-look", mode, "-FieldOpen", server.url("/").absoluteString] + extra
        app.launch()
        return app
    }

    @MainActor private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = app.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = ProcessInfo.processInfo.environment["SHOTS"] {
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: folder).appending(path: "\(name)-\(mode).png"))
        }
    }

    @MainActor private func press(_ app: XCUIApplication, _ link: String, wait: Double = 4, name: String) async throws {
        let element = app.links[link].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 10), "No link \(link)")
        element.press(forDuration: 1.0)
        try await Task.sleep(for: .milliseconds(450))
        shoot(app, name + "-checking")
        try await Task.sleep(for: .seconds(wait))
        shoot(app, name)
    }

    /// A fresh launch for each, since a tap that closes the menu can land on
    /// its preview and open the page.
    @MainActor func testVerdicts() async throws {
        for (link, name) in [("A story behind a paywall", "paywall"), ("Your account", "signin"), ("The morning news, behind a cookie wall", "cookiewall"),
                             ("A heavy page", "heavy"), ("A plain page", "clear"), ("A page with trackers", "trackers"),
                             ("A bot check", "botcheck"), ("A page that is gone", "missing"), ("A slow page", "slow"),
                             ("A page that never answers", "hang")] {
            // ONLY=paywall,heavy runs just those.
            if let only = ProcessInfo.processInfo.environment["ONLY"], !only.split(separator: ",").contains(Substring(name)) { continue }
            let app = launch()
            _ = app.staticTexts["Things to read"].waitForExistence(timeout: 10)
            try await Task.sleep(for: .seconds(1.5))
            try await press(app, link, wait: name == "hang" ? 7 : 4, name: name)
            app.terminate()
        }
    }

    /// Low Power Mode: no check until Check Link, which keeps the menu up.
    @MainActor func testLowPower() async throws {
        let app = launch(["-FieldLowPower", "YES"])
        _ = app.staticTexts["Things to read"].waitForExistence(timeout: 10)
        try await Task.sleep(for: .seconds(1.5))
        app.links["A story behind a paywall"].firstMatch.press(forDuration: 1.0)
        try await Task.sleep(for: .seconds(1.5))
        shoot(app, "lowpower-asked")
        app.buttons["Check Link"].firstMatch.tap()
        try await Task.sleep(for: .seconds(4))
        shoot(app, "lowpower-checked")
    }
}

/// The tour's pages, on 127.0.0.1.
final class TourServer: @unchecked Sendable {
    private let listener: NWListener
    private let port: UInt16
    private static let queue = DispatchQueue(label: "com.connork.field.perftests.linkcheck")
    /// Connections kept open and never answered. Only touched on `queue`.
    nonisolated(unsafe) private static var held: [NWConnection] = []

    private init(listener: NWListener, port: UInt16) {
        self.listener = listener
        self.port = port
    }

    func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }

    func stop() { listener.cancel() }

    static func start() async throws -> TourServer {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            receive(on: connection, buffer: Data())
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
        return TourServer(listener: listener, port: port)
    }

    private static func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
            let buffer = buffer + (data ?? Data())
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                let path = head.split(separator: " ", maxSplits: 2).dropFirst().first.map(String.init) ?? "/"
                respond(on: connection, path: path)
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                receive(on: connection, buffer: buffer)
            }
        }
    }

    static let style = """
        <!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'>
        <style>body{margin:0;font:18px/1.5 -apple-system;color:#1a1a1a;background:#fff}
        @media (prefers-color-scheme:dark){body{background:#1c1c1e;color:#eee}}
        header{height:34vh;background:linear-gradient(160deg,#c9d6df,#52616b)}main{padding:8px 22px 40px}
        h1{font:600 28px/1.2 -apple-system;margin:22px 0 10px}p{margin:0 0 14px}</style>
        """

    static func article(_ title: String, hue: Int, extra: String = "") -> String {
        style + "<title>\(title)</title><header style='background:linear-gradient(160deg,hsl(\(hue),40%,78%),hsl(\(hue),35%,38%))'></header><main><h1>\(title)</h1>"
            + String(repeating: "<p>The harbour was quiet that morning, and the ferries ran late again. Nobody seemed to mind.</p>", count: 12)
            + "</main>" + extra
    }

    private static func respond(on connection: NWConnection, path: String) {
        // Late enough that the strip is seen checking.
        // Never answers: the strip checks, then gives up.
        if path == "/hang" { return held.append(connection) }
        if path == "/slow" {
            queue.asyncAfter(deadline: .now() + 2.5) { respond(on: connection, path: "/plain") }
            return
        }
        var headers: [String] = []
        let (status, type, body): (String, String, String) = switch path {
        case "/":
            ("200 OK", "text/html", style + "<title>Things to read</title><main style='padding-top:70px'><h1>Things to read</h1>"
                + [("/paywall", "A story behind a paywall"), ("/private-thing", "Your account"), ("/cookie-wall", "The morning news, behind a cookie wall"),
                   ("/heavy", "A heavy page"), ("/plain", "A plain page"), ("/trackers", "A page with trackers"), ("/bot", "A bot check"),
                   ("/gone", "A page that is gone"), ("/slow", "A slow page"), ("/hang", "A page that never answers")]
                .map { "<p style='margin:0 0 22px'><a style='font-size:21px' href='\($0.0)'>\($0.1)</a></p>" }.joined() + "</main>")
        case "/paywall":
            ("200 OK", "text/html", article("The ferry that never came", hue: 205, extra: """
                <script type="application/ld+json">{"@type":"NewsArticle","isAccessibleForFree":false}</script>
                <div style='position:fixed;left:0;right:0;bottom:0;padding:24px;background:#fff;box-shadow:0 -8px 30px #0003;font-weight:600'>Subscribe to keep reading</div>
                """))
        case "/private-thing":
            ("302 Found", "text/html", "")
        case let path where path.hasPrefix("/accounts/login"):
            ("200 OK", "text/html", style + "<title>Sign in</title><main style='padding-top:120px'><h1>Sign in</h1>"
                + "<p><input placeholder=Email style='width:100%;font-size:18px;padding:10px'></p>"
                + "<p><input type=password placeholder=Password style='width:100%;font-size:18px;padding:10px'></p></main>")
        case "/cookie-wall":
            ("200 OK", "text/html", article("Markets open higher", hue: 140, extra: """
                <style>html,body{overflow:hidden}</style>
                <div id='onetrust-consent-sdk' style='position:fixed;inset:0;background:#0009'>
                <div id='onetrust-banner-sdk' style='position:absolute;left:18px;right:18px;top:28%;padding:24px;background:#fff;color:#111;border-radius:14px'>
                <b>We value your privacy</b><p>We and our 847 partners store and access information on your device.</p></div></div>
                """))
        case "/heavy":
            ("200 OK", "text/html", article("A gallery of every boat", hue: 30, extra: "<script src='/big.js'></script>"))
        case "/big.js":
            ("200 OK", "text/javascript", "/*" + String(repeating: "boat ", count: 1_700_000) + "*/")
        case "/trackers":
            ("200 OK", "text/html", article("Ten quiet places", hue: 280, extra: """
                <script src='https://www.googletagmanager.com/gtag/js?id=G-X'></script>
                <script src='https://connect.facebook.net/en_US/fbevents.js'></script>
                <script src='https://static.hotjar.com/c/hotjar-1.js'></script>
                """))
        case "/bot":
            ("403 Forbidden", "text/html", style + "<title>Just a moment...</title><main style='padding-top:140px'><h1>Checking your browser</h1></main>")
        case "/plain":
            ("200 OK", "text/html", article("How to fold a paper boat", hue: 50))
        default:
            ("404 Not Found", "text/html", style + "<title>Not found</title><main style='padding-top:140px'><h1>Not found</h1></main>")
        }
        if path == "/private-thing" { headers.append("Location: /accounts/login?next=%2Fprivate-thing") }
        if path == "/bot" { headers.append("cf-mitigated: challenge") }
        let data = Data(body.utf8)
        let head = (["HTTP/1.1 \(status)", "Content-Type: \(type); charset=utf-8", "Content-Length: \(data.count)",
                     "Cache-Control: no-store", "Connection: close"] + headers).joined(separator: "\r\n") + "\r\n\r\n"
        connection.send(content: Data(head.utf8) + data, completion: .contentProcessed { _ in connection.cancel() })
    }
}
