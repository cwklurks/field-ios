// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
@testable import FieldKit
import os
import Testing
@testable import Field

/// A model that answers as it's told and keeps what it was asked.
nonisolated final class ScriptedFocusModel: FocusLanguageModel {
    struct Refused: Error {}

    private let answer: Bool?
    private let asked = OSAllocatedUnfairLock(initialState: [String]())

    /// Nil refuses, as the real one does behind a guardrail.
    init(answer: Bool?) { self.answer = answer }

    var questions: [String] { asked.withLock { $0 } }

    func onTopic(_ question: String, instructions: String) async throws -> Bool {
        asked.withLock { $0.append(question) }
        guard let answer else { throw Refused() }
        return answer
    }
}

/// Who decides, and when the model is asked at all.
@MainActor struct FocusJudgeTests {
    static let goal = "finish the chem lab report"
    static let engine = "https://duckduckgo.com/?q=%s"

    static func judge(_ model: ScriptedFocusModel?, lowPower: Bool = false) -> FocusJudge {
        FocusJudge(model: { model }, lowPower: { lowPower }, feeds: [])
    }

    static func page(_ address: String, _ title: String = "") -> FocusRules.Page {
        FocusRules.Page(url: URL(string: address)!, title: title)
    }

    @Test func whatTheRulesKnowNeverReachesTheModel() async {
        let model = ScriptedFocusModel(answer: false)
        let judge = Self.judge(model)
        let search = await judge.rule(on: Self.page("https://duckduckgo.com/?q=titration"), goal: Self.goal,
                                      engine: Self.engine, known: []) { "never read" }
        #expect(search == .init(verdict: .on))
        let feed = await judge.rule(on: Self.page("https://www.youtube.com/"), goal: Self.goal,
                                    engine: Self.engine, known: []) { "never read" }
        #expect(feed == .init(verdict: .off))
        #expect(model.questions.isEmpty)
    }

    @Test func whatTheyCannotSayIsTheModelsWithThePagesText() async {
        let model = ScriptedFocusModel(answer: false)
        let ruling = await Self.judge(model).rule(
            on: Self.page("https://shop.example/trainers?ref=abc", "Running shoes"), goal: Self.goal,
            engine: Self.engine, known: []) { "Free delivery on all trainers this week." }
        #expect(ruling == .init(verdict: .off, byModel: true))
        let question = model.questions.first ?? ""
        #expect(question.contains(Self.goal))
        #expect(question.contains("shop.example"))
        #expect(question.contains("Running shoes"))
        #expect(question.contains("Free delivery"))
        // The address's path and query stay out of it.
        #expect(!question.contains("ref=abc"))
    }

    @Test func lowPowerModeIsTheRulesOnly() async {
        let model = ScriptedFocusModel(answer: false)
        let read = OSAllocatedUnfairLock(initialState: 0)
        let ruling = await Self.judge(model, lowPower: true).rule(
            on: Self.page("https://shop.example/trainers", "Running shoes"), goal: Self.goal,
            engine: Self.engine, known: []) {
                read.withLock { $0 += 1 }
                return "text"
            }
        // The rules' lean for a site they don't know: let it be.
        #expect(ruling == .init(verdict: .on))
        #expect(model.questions.isEmpty)
        #expect(read.withLock { $0 } == 0)
    }

    @Test func noModelOrARefusalFallsBackToTheRules() async {
        let none = await Self.judge(nil).rule(on: Self.page("https://shop.example/trainers"), goal: Self.goal,
                                              engine: Self.engine, known: []) { "text" }
        #expect(none == .init(verdict: .on))
        let refusing = ScriptedFocusModel(answer: nil)
        let refused = await Self.judge(refusing).rule(on: Self.page("https://www.reddit.com/r/running/comments/1"),
                                                      goal: Self.goal, engine: Self.engine, known: []) { "text" }
        // A feed site's page that doesn't say the goal leans off.
        #expect(refused == .init(verdict: .off))
        #expect(refusing.questions.count == 1)
    }
}

/// Focus in the browser, against real pages on the loopback server: its
/// 127.0.0.1 stands in for a feed, its localhost for an ordinary site.
@Suite(.serialized)
@MainActor struct FocusTests {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("FocusTests-\(UUID().uuidString)", isDirectory: true)

    func clean() { try? FileManager.default.removeItem(at: directory) }

    static func server() async throws -> PrivateServer {
        try await PrivateServer.start { path, _ in
            .init(body: "<!doctype html><title>Page \(path)</title><p>Some words about \(path).</p>")
        }
    }

    /// A browser whose Focus takes 127.0.0.1 for a feed and has no model,
    /// with a library of its own so the simulator's is never touched.
    func browser(model: ScriptedFocusModel? = nil, lowPower: Bool = false) async throws -> (Browser, SavedStore) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let browser = Browser(restoring: false)
        let saved = SavedStore(directory: directory, wait: .milliseconds(10), seed: 0)
        await saved.load()
        browser.focus.saved = saved
        browser.focus.judge = FocusJudge(model: { model }, lowPower: { lowPower }, feeds: ["127.0.0.1"], site: { $0 })
        return (browser, saved)
    }

    /// Waits until `met`, for as long as a page takes to load.
    func until(_ what: String, _ met: () -> Bool) async throws {
        for _ in 0..<400 where !met() { try await Task.sleep(for: .milliseconds(25)) }
        try #require(met(), "never: \(what)")
    }

    /// Goes there and waits for Focus to have counted the page.
    func open(_ url: URL, in browser: Browser) async throws {
        let before = (browser.focus.session?.onPages ?? 0) + (browser.focus.session?.offPages ?? 0)
        browser.go(to: url)
        try await until("\(url) counted") {
            (browser.focus.session?.onPages ?? 0) + (browser.focus.session?.offPages ?? 0) > before
        }
    }

    @Test func anOffTopicPageAsksAndSaveForLaterPutsItOff() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let (browser, saved) = try await browser()
        #expect(browser.focus.start(goal: "Finish the chem lab report", length: .minutes(25)))
        #expect(browser.focus.isOn)

        let notes = server.otherSite.appending(path: "notes")
        try await open(notes, in: browser)
        #expect(browser.focus.prompt == nil)
        #expect(browser.focus.session?.onPages == 1)

        let feed = server.url
        try await open(feed, in: browser)
        try await until("the feed asks") { browser.focus.prompt(on: browser.tab) != nil }
        #expect(browser.focus.session?.offPages == 1)

        browser.focus.saveForLater()
        #expect(browser.focus.prompt == nil)
        // In Saved, unread: that's Read later.
        let later = try #require(saved.saved.readLater.first { $0.url == feed })
        #expect(browser.focus.session?.later == [later.id])
        #expect(browser.toaster.text == "Saved to Read later.")
        // And off the screen: back where it was come from.
        try await until("back on the notes") { browser.tab.url == notes && !browser.tab.isLoading }

        // Undo: not saved, not on the shelf, back, and not asked about again.
        browser.toaster.take()
        #expect(!saved.contains(feed))
        #expect(browser.focus.session?.later == [])
        try await until("the feed again") { browser.tab.url == feed && !browser.tab.isLoading }
        try await Task.sleep(for: .milliseconds(200))
        #expect(browser.focus.prompt == nil)
        // The same page, counted once.
        #expect(browser.focus.session?.offPages == 1)
    }

    @Test func aPageWithNowhereToGoBackToClosesItsTab() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let (browser, saved) = try await browser()
        browser.focus.start(goal: "Finish the chem lab report", length: .open)
        let feed = server.url
        try await open(feed, in: browser)
        try await until("the feed asks") { browser.focus.prompt(on: browser.tab) != nil }
        let asked = browser.tab

        browser.focus.saveForLater()
        #expect(saved.contains(feed))
        #expect(!browser.everyday.all.contains { $0 === asked })
        #expect(browser.tab.url == nil)

        browser.toaster.take()
        #expect(browser.tab.url == feed)
        #expect(!saved.contains(feed))
    }

    @Test func openAnywayQuietsTheSiteForTheSession() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let (browser, saved) = try await browser()
        browser.focus.start(goal: "Finish the chem lab report", length: .minutes(50))
        try await open(server.url, in: browser)
        try await until("the feed asks") { browser.focus.prompt(on: browser.tab) != nil }

        browser.focus.openAnyway()
        #expect(browser.focus.prompt == nil)
        #expect(browser.tab.url == server.url)
        #expect(saved.saved.pages.isEmpty)

        // Another of its pages: counted off topic, and not asked about.
        try await open(server.url.appending(path: "feed"), in: browser)
        try await Task.sleep(for: .milliseconds(200))
        #expect(browser.focus.prompt == nil)
        #expect(browser.focus.session?.offPages == 2)
        #expect(browser.focus.session?.pulls["127.0.0.1"]?.pages == 2)
    }

    /// A page that loads itself again with a token in its query, as a feed
    /// does on arrival, is one page.
    @Test func aRedirectHopIsCountedOnce() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let (browser, _) = try await browser()
        browser.focus.start(goal: "Finish the chem lab report", length: .minutes(25))
        try await open(server.url, in: browser)
        let hop = server.url.appending(queryItems: [.init(name: "rdt", value: "123")])
        browser.go(to: hop)
        try await until("the hop loads") { browser.tab.url == hop && !browser.tab.isLoading }
        try await Task.sleep(for: .milliseconds(300))
        #expect(browser.focus.session?.offPages == 1)
        #expect(browser.focus.prompt(on: browser.tab) != nil)
    }

    @Test func privateTabsAreNeverWatched() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let (browser, _) = try await browser()
        browser.focus.start(goal: "Finish the chem lab report", length: .minutes(25))
        browser.enterPrivate()
        browser.go(to: server.url)
        try await until("the private page loads") { browser.tab.url == server.url && !browser.tab.isLoading }
        try await Task.sleep(for: .milliseconds(300))
        #expect(browser.focus.prompt == nil)
        #expect(browser.focus.session?.offPages == 0)
        #expect(browser.focus.session?.onPages == 0)
        #expect(browser.focus.session?.pulls.isEmpty == true)
        // Nor is time there anyone's.
        var now = Date.now
        browser.focus.clock = { now }
        browser.focus.tick()
        now += 1
        browser.focus.tick()
        #expect(browser.focus.session?.offSeconds == 0)
        #expect(browser.focus.session?.onSeconds == 0)
        // And there's no Focus in a private page's menu.
        #expect(browser.focusMenu().isEmpty)
    }

    @Test func theModelIsAskedWithThePagesOwnText() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let model = ScriptedFocusModel(answer: false)
        let (browser, _) = try await browser(model: model)
        browser.focus.start(goal: "Finish the chem lab report", length: .minutes(25))
        // localhost is no feed and says nothing of the goal: the model's call.
        try await open(server.otherSite.appending(path: "trainers"), in: browser)
        try await until("it asks") { browser.focus.prompt(on: browser.tab) != nil }
        let question = try #require(model.questions.first)
        #expect(question.contains("Some words about /trainers."))
        #expect(question.contains("Finish the chem lab report"))
    }

    @Test func timeGoesToThePageOnScreenAndTheSessionEndsWhenDue() async throws {
        defer { clean() }
        let server = try await Self.server()
        defer { server.stop() }
        let (browser, _) = try await browser()
        var now = Date.now
        browser.focus.clock = { now }
        browser.focus.start(goal: "Finish the chem lab report", length: .minutes(25))
        #expect(browser.focus.mark == .left(1))
        try await open(server.otherSite.appending(path: "notes"), in: browser)
        browser.focus.tick()
        for _ in 0..<90 {
            now += 1
            browser.focus.tick()
        }
        #expect(browser.focus.session?.onSeconds == 90)
        #expect(browser.focus.mark == .left(24.0 / 25))
        #expect(browser.focus.status == "24 min left")

        // Away for a while: that time is nobody's.
        now += 600
        browser.focus.tick()
        #expect(browser.focus.session?.onSeconds == 90)

        now += 20 * 60
        browser.focus.tick()
        #expect(!browser.focus.isOn)
        #expect(browser.focus.mark == nil)
        #expect(browser.toaster.text == "Focus is over.")
        let report = try #require(browser.focus.report)
        #expect(!report.running)
        #expect(abs(report.summary.ran - 25 * 60) < 0.001)
        #expect(report.summary.onSeconds == 90)
    }

    @Test func anEmptyGoalStartsNothing() async throws {
        defer { clean() }
        let (browser, _) = try await browser()
        #expect(!browser.focus.start(goal: "   ", length: .minutes(25)))
        #expect(!browser.focus.isOn)
        #expect(browser.focus.report == nil)
    }
}

/// focus.json: the session running survives the app, the last one ended is
/// kept, and Forget drops it.
@MainActor struct FocusFileTests {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("FocusFileTests-\(UUID().uuidString)", isDirectory: true)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func clean() { try? FileManager.default.removeItem(at: directory) }

    @Test func aRunningSessionComesBackAndADueOneIsTheLast() async throws {
        defer { clean() }
        let first = Focus(directory: directory)
        await first.load()
        first.start(goal: "Read chapter four", length: .minutes(25))
        await first.flush()

        let second = Focus(directory: directory)
        await second.load()
        #expect(second.isOn)
        #expect(second.session?.goal == "Read chapter four")

        // Opened again an hour on: it ended when it was due.
        let third = Focus(directory: directory)
        third.clock = { .now + 3_600 }
        var said: [String] = []
        third.offer = { text, _ in said.append(text) }
        await third.load()
        #expect(!third.isOn)
        #expect(third.last?.goal == "Read chapter four")
        let ran = try #require(third.report?.summary.ran)
        #expect(abs(ran - 25 * 60) < 0.001)
        #expect(said == ["Focus ended while you were away."])

        third.forget()
        await third.flush()
        let fourth = Focus(directory: directory)
        await fourth.load()
        #expect(fourth.last == nil)
        #expect(fourth.report == nil)
    }

    @Test func theLastSummaryIsGoneAfterAWeek() async throws {
        defer { clean() }
        let first = Focus(directory: directory)
        await first.load()
        first.start(goal: "Read chapter four", length: .open)
        first.end()
        await first.flush()

        let soon = Focus(directory: directory)
        soon.clock = { .now + 6 * 86_400 }
        await soon.load()
        #expect(soon.last != nil)

        let late = Focus(directory: directory)
        late.clock = { .now + 8 * 86_400 }
        await late.load()
        #expect(late.last == nil)
    }

    @Test func withNowhereToKeepItNothingIsWritten() async throws {
        defer { clean() }
        let focus = Focus(directory: nil)
        await focus.load()
        focus.start(goal: "Read chapter four", length: .open)
        await focus.flush()
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files.isEmpty)
    }
}
