import Foundation
import Testing
import UIKit
import WebKit
@testable import Field

/// A page's alert, confirm and prompt, and a site's sign-in, against real
/// pages in a real tab, with a stand-in for the alert that answers as told.
@Suite(.serialized)
@MainActor struct PagePromptsTests {
    /// What was asked, and how the stand-in answers each.
    final class Asked {
        var dialogs: [PagePrompts.Dialog] = []
        var answers: [PagePrompts.Answer] = []
        var reply: (PagePrompts.Dialog) -> PagePrompts.Answer = { _ in .ok() }
    }

    let asked = Asked()

    init() {
        let asked = asked
        PagePrompts.presenter = { dialog, _, answer in
            asked.dialogs.append(dialog)
            let given = asked.reply(dialog)
            asked.answers.append(given)
            answer(given)
            return true
        }
    }

    // MARK: - the pieces

    @Test func titleNamesTheFramesSite() {
        #expect(PagePrompts.title(host: "example.com") == "example.com says")
        #expect(PagePrompts.title(host: "") == "This page says")
    }

    /// Basic, Digest and NTLM only; a certificate, the server's or yours,
    /// and a proxy's sign-in stay WebKit's.
    @Test func asksOnlyForSignIns() {
        #expect(PagePrompts.asks(method: NSURLAuthenticationMethodHTTPBasic, proxy: false))
        #expect(PagePrompts.asks(method: NSURLAuthenticationMethodHTTPDigest, proxy: false))
        #expect(PagePrompts.asks(method: NSURLAuthenticationMethodNTLM, proxy: false))
        #expect(!PagePrompts.asks(method: NSURLAuthenticationMethodServerTrust, proxy: false))
        #expect(!PagePrompts.asks(method: NSURLAuthenticationMethodClientCertificate, proxy: false))
        #expect(!PagePrompts.asks(method: NSURLAuthenticationMethodNegotiate, proxy: false))
        #expect(!PagePrompts.asks(method: NSURLAuthenticationMethodHTTPBasic, proxy: true))
    }

    @Test func signInSaysWhetherItsPrivate() {
        let secure = PagePrompts.signIn(host: "example.com", insecure: false, failed: false)
        #expect(secure.title == "Sign in to example.com")
        #expect(secure.message == "Your password goes over a private connection.")
        let open = PagePrompts.signIn(host: "example.com", insecure: true, failed: true)
        #expect(open.message == "Those details didn't work. This connection isn't private, so your password can be read on the way.")
    }

    /// After a couple, each offers a stop; once stopped, none are shown.
    @Test func tooManyOffersAStop() {
        var count = PagePrompts.Count()
        #expect(count.next() == false)
        #expect(count.next() == false)
        #expect(count.next() == true)
        count.stop()
        #expect(count.next() == nil)
    }

    @Test func onceAnswersOnceAndCancelsWhenLetGo() {
        var given: [PagePrompts.Answer] = []
        var once: PagePrompts.Once? = PagePrompts.Once { given.append($0) }
        once?(.ok())
        once?(.cancel)
        once = nil
        #expect(given == [.ok()])
        once = PagePrompts.Once { given.append($0) }
        once = nil
        #expect(given == [.ok(), .cancel])
    }

    /// Tab, and Private's delegate in front of a private tab, both answer.
    @Test func delegatesAnswer() {
        let tab = Tab(history: HistoryStore(directory: URL(filePath: "/dev/null"), seed: 0))
        let wrapper = PrivateUIDelegate(wrapping: tab) { _, _ in nil }
        let ui = [
            #selector(WKUIDelegate.webView(_:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:)),
            #selector(WKUIDelegate.webView(_:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:)),
            #selector(WKUIDelegate.webView(_:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:)),
        ]
        for selector in ui {
            #expect(tab.responds(to: selector))
            #expect(wrapper.responds(to: selector))
        }
        #expect(tab.responds(to: #selector(WKNavigationDelegate.webView(_:didReceive:completionHandler:))))
    }

    // MARK: - in a tab

    @Test func alertConfirmAndPrompt() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let tab = try await Self.tab(server.url)
        asked.reply = { dialog in
            if case .prompt(let text) = dialog.kind { return .ok(text + "!") }
            return dialog.message == "No?" ? .cancel : .ok()
        }
        #expect(try await Self.run("alert('Hi'); return 1", in: tab) as? Int == 1)
        #expect(try await Self.run("return confirm('Yes?')", in: tab) as? Bool == true)
        #expect(try await Self.run("return confirm('No?')", in: tab) as? Bool == false)
        #expect(try await Self.run("return prompt('Name?', 'Ann')", in: tab) as? String == "Ann!")
        asked.reply = { _ in .cancel }
        #expect(try await Self.run("return prompt('Name?', 'Ann')", in: tab) == nil)
        let host = server.url.host() ?? ""
        #expect(asked.dialogs.first == PagePrompts.Dialog(kind: .alert, title: "\(host) says", message: "Hi"))
        #expect(asked.dialogs[3].kind == .prompt("Ann"))
    }

    /// A frame from another site speaks as itself.
    @Test func aFrameSaysWhereItsFrom() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let tab = try await Self.tab(server.url.appending(path: "framed").appending(queryItems: [.init(name: "o", value: server.otherSite.absoluteString)]))
        #expect(await Self.eventually { self.asked.dialogs.contains { $0.message == "From the frame" } })
        #expect(asked.dialogs.first { $0.message == "From the frame" }?.title == "localhost says")
        _ = tab
    }

    /// A tab that isn't on screen is answered Cancel, and shows nothing.
    @Test func aHiddenTabIsAnsweredCancel() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let tab = try await Self.tab(server.url)
        tab.visible = false
        #expect(try await Self.run("return confirm('Yes?')", in: tab) as? Bool == false)
        #expect(try await Self.run("return prompt('Name?', 'Ann')", in: tab) == nil)
        #expect(try await Self.run("alert('Hi'); return 1", in: tab) as? Int == 1)
        #expect(asked.dialogs.isEmpty)
    }

    /// The third offers a stop; stopped, the page's dialogs are answered at
    /// once until a new page comes.
    @Test func aPageCanBeStopped() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let tab = try await Self.tab(server.url)
        asked.reply = { $0.offersStop ? .stop : .ok() }
        for _ in 0..<3 { _ = try await Self.run("alert('Again'); return 1", in: tab) }
        #expect(asked.dialogs.map(\.offersStop) == [false, false, true])
        #expect(try await Self.run("return confirm('Still?')", in: tab) as? Bool == false)
        #expect(asked.dialogs.count == 3)
        try await Self.load(server.url, in: tab)
        #expect(try await Self.run("return confirm('Again?')", in: tab) as? Bool == true)
        #expect(asked.dialogs.last?.offersStop == false)
    }

    @Test func aPrivateTabAsksToo() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        // A tab holds its space weakly.
        let space = PrivateSpace()
        let tab = try await Self.tab(server.url, space: space)
        #expect(tab.web?.uiDelegate is PrivateUIDelegate)
        #expect(try await Self.run("return confirm('Yes?')", in: tab) as? Bool == true)
        #expect(asked.dialogs.count == 1)
    }

    /// A tab put to sleep under its alert takes the alert with it, answered
    /// Cancel, so WebKit isn't left waiting.
    @Test func sleepingUnderAnAlertCancelsIt() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let tab = try await Self.tab(server.url)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        let web = try #require(tab.web)
        window.rootViewController?.view.addSubview(web)
        var given: PagePrompts.Answer?
        PagePrompts.presenter = { dialog, web, answer in
            PageAlerts.present(dialog, over: web) { given = $0; answer($0) }
        }
        Task { _ = try? await web.callAsyncJavaScript("return confirm('Stay?')", contentWorld: .page) }
        #expect(await Self.eventually { window.rootViewController?.presentedViewController is UIAlertController })
        tab.sleep()
        #expect(given == .cancel)
        #expect(await Self.eventually { window.rootViewController?.presentedViewController == nil })
    }

    @Test func notShownWithoutAWindow() async throws {
        let web = WKWebView()
        var given: PagePrompts.Answer?
        #expect(!PageAlerts.present(PagePrompts.Dialog(kind: .alert, title: "", message: ""), over: web) { given = $0 })
        #expect(given == nil)
    }

    // MARK: - signing in

    @Test func signsIn() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        asked.reply = { _ in .signIn(user: "ann", password: "secret") }
        let tab = try await Self.tab(server.url.appending(path: "private"))
        #expect(try await Self.run("return document.body.textContent", in: tab) as? String == "Welcome, Ann")
        #expect(asked.dialogs.count == 1)
        let host = server.url.host() ?? ""
        #expect(asked.dialogs.first == PagePrompts.signIn(host: host, insecure: true, failed: false))
    }

    @Test func saysWhenDetailsDidntWork() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        asked.reply = { [asked] _ in
            asked.dialogs.count == 1 ? .signIn(user: "ann", password: "wrong") : .signIn(user: "ann", password: "secret")
        }
        let tab = try await Self.tab(server.url.appending(path: "private"))
        #expect(try await Self.run("return document.body.textContent", in: tab) as? String == "Welcome, Ann")
        #expect(asked.dialogs.count == 2)
        #expect(asked.dialogs.last?.message.hasPrefix("Those details didn't work.") == true)
    }

    @Test func cancelDoesntSignIn() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        asked.reply = { _ in .cancel }
        let tab = try await Self.tab(server.url, wait: true)
        tab.load(server.url.appending(path: "private"))
        #expect(await Self.eventually { self.asked.dialogs.count == 1 && tab.isLoading == false })
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await Self.run("return document.body.textContent", in: tab) as? String != "Welcome, Ann")
    }

    @Test func aPrivateTabSignsIn() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        asked.reply = { _ in .signIn(user: "ann", password: "secret") }
        let space = PrivateSpace()
        let tab = try await Self.tab(server.url.appending(path: "private"), space: space)
        #expect(tab.web?.configuration.websiteDataStore.isPersistent == false)
        #expect(try await Self.run("return document.body.textContent", in: tab) as? String == "Welcome, Ann")
    }

    // MARK: -

    static func server() async throws -> PrivateServer {
        let good = "Basic " + Data("ann:secret".utf8).base64EncodedString()
        return try await PrivateServer.start { path, head in
            if path.hasPrefix("/private") {
                let signedIn = head.split(separator: "\r\n").contains { $0.lowercased() == "authorization: \(good.lowercased())" }
                if signedIn { return .init(body: "<!doctype html><body>Welcome, Ann</body>") }
                return .init(body: "<!doctype html><body>Who are you?</body>", status: "401 Unauthorized",
                             headers: ["WWW-Authenticate: Basic realm=\"Field\""])
            }
            if path.hasPrefix("/framed") {
                let other = path.components(separatedBy: "o=").last?.removingPercentEncoding ?? ""
                return .init(body: "<!doctype html><body><iframe src=\"\(other)frame\"></iframe></body>")
            }
            if path.hasPrefix("/frame") {
                return .init(body: "<!doctype html><script>alert('From the frame')</script>")
            }
            return .init(body: "<!doctype html><body>Hello</body>")
        }
    }

    static func tab(_ url: URL, space: PrivateSpace? = nil, wait: Bool = true) async throws -> Tab {
        let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("PagePromptsTests-\(UUID().uuidString)"))
        let tab = Tab(history: history)
        tab.space = space
        tab.build()
        tab.show()
        try await load(url, in: tab)
        return tab
    }

    static func load(_ url: URL, in tab: Tab) async throws {
        var done = false
        tab.finished = { _ in done = true }
        tab.load(url)
        try #require(await eventually { done })
    }

    static func run(_ script: String, in tab: Tab) async throws -> Any? {
        let result = try await tab.web?.callAsyncJavaScript(script, contentWorld: .page)
        return result is NSNull ? nil : result
    }

    static func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }
}
