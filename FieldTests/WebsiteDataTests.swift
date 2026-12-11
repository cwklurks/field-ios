// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
import Testing
import WebKit
@testable import Field

/// Clear Cookies and Website Data against real pages: your tabs' cookies
/// and storage go, a page left open is signed out on its next load, and
/// Private's store and the blocker's compiled lists are left alone.
@Suite(.serialized)
@MainActor struct WebsiteDataTests {
    static func server() async throws -> PrivateServer {
        try await PrivateServer.start { path, head in
            if path.hasPrefix("/set") {
                return .init(body: """
                <!doctype html><script>localStorage.setItem("field", "kept")</script>
                """, headers: ["Set-Cookie: field=signed-in; Max-Age=3600; Path=/"])
            }
            let cookie = head.split(separator: "\r\n").first { $0.lowercased().hasPrefix("cookie:") } ?? "none"
            return .init(body: "<!doctype html><p id=cookie>\(cookie)</p>")
        }
    }

    func cookies(_ store: WKWebsiteDataStore, _ server: PrivateServer) async -> [HTTPCookie] {
        await store.httpCookieStore.allCookies().filter { $0.domain == server.url.host() }
    }

    func sent(_ page: PrivatePage, _ server: PrivateServer) async throws -> String? {
        try await page.open(server.url.appending(path: "echo"))
        return try await page.page("document.getElementById('cookie').textContent") as? String
    }

    @Test func everydayDataGoesAndPrivatesStays() async throws {
        let server = try await Self.server()
        defer { server.stop() }
        let everyday = PrivatePage(WKWebViewConfiguration())
        #expect(everyday.web.configuration.websiteDataStore === WKWebsiteDataStore.default())
        try await everyday.open(server.url.appending(path: "set"))
        #expect(try await sent(everyday, server) == "Cookie: field=signed-in")

        let space = PrivateSpace()
        let config = WKWebViewConfiguration()
        space.configure(config)
        let hidden = PrivatePage(config)
        try await hidden.open(server.url.appending(path: "set"))
        #expect(await cookies(space.dataStore, server).count == 1)

        let rules = WKContentRuleListStore.default()!
        let id = "WebsiteDataTests-\(UUID().uuidString)"
        _ = try await rules.compileContentRuleList(
            forIdentifier: id,
            encodedContentRuleList: #"[{"trigger":{"url-filter":"never-\#(id)"},"action":{"type":"block"}}]"#
        )
        defer { Task { try? await rules.removeContentRuleList(forIdentifier: id) } }

        await WebsiteData.clear()

        #expect(await cookies(.default(), server).isEmpty)
        let records = await WKWebsiteDataStore.default().dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        #expect(!records.contains { $0.displayName == server.url.host() })
        // The tab keeps its page; its next load goes signed out.
        #expect(try await sent(everyday, server) == "none")

        #expect(await cookies(space.dataStore, server).count == 1)
        #expect(try await sent(hidden, server) == "Cookie: field=signed-in")
        #expect(await rules.availableIdentifiers().contains(id))
    }
}

private extension WKContentRuleListStore {
    func availableIdentifiers() async -> [String] {
        await withCheckedContinuation { done in
            getAvailableContentRuleListIdentifiers { done.resume(returning: $0 ?? []) }
        }
    }
}
