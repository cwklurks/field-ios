// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import SwiftUI
import UIKit

/// Focus: a study block with a goal typed at its start. While it runs, each
/// page that finishes loading in an everyday tab is judged on topic or off
/// (FocusJudge), on the phone. An off-topic page isn't blocked: it's asked
/// whether it can wait (FocusPrompt), and goes to Saved's "Read later" or
/// stays open. At the end there's a summary of how it went (FocusReport).
///
/// Private tabs are never watched: only everyday tabs are wired to this
/// (Browser.makeFocus), and nothing about a private tab is counted or kept.
/// What's kept is FieldKit's FocusSession, sites and numbers, in focus.json:
/// the session running, and the last one ended for a week.
@MainActor @Observable final class Focus {
    /// A session is running.
    private(set) var isOn = false
    /// What the bar's mark shows: how much of the session is left.
    private(set) var mark: FocusMark.State?
    /// The off-topic page that's asking whether it can wait.
    private(set) var prompt: Prompt?
    /// The last session ended, kept a week for its summary.
    private(set) var last: FocusSession?
    /// The session running. Not watched, since it changes every second:
    /// what's shown of it is `isOn`, `mark` and `prompt`.
    @ObservationIgnored private(set) var session: FocusSession?

    /// Held by the tab and the site, not the address: a page may rewrite
    /// its own address once it's loaded, and it's still the page asked about.
    struct Prompt: Equatable {
        let tab: UUID
        /// Its registrable domain: what Open anyway quiets.
        let site: String
    }

    /// Who says whether a page is on topic. The tests pass a script.
    @ObservationIgnored var judge = FocusJudge()
    /// The time, for the tests to move.
    @ObservationIgnored var clock: () -> Date = { .now }

    // The browser's side of it, wired by Browser.makeFocus.
    @ObservationIgnored var saved: SavedStore?
    @ObservationIgnored var announce: (String) -> Void = { _ in }
    @ObservationIgnored var offer: (String, Toaster.Offer) -> Void = { _, _ in }
    /// The everyday tab whose page is on screen: nil in Private, in the
    /// grid, or under the field.
    @ObservationIgnored var onScreen: () -> Tab? = { nil }
    @ObservationIgnored var tab: (UUID) -> Tab? = { _ in nil }
    /// Takes a tab's page off screen (back, or its tab closed) and gives
    /// the way to bring it back.
    @ObservationIgnored var leave: (Tab) -> () -> Void = { _ in {} }
    @ObservationIgnored var showSummary: () -> Void = {}

    /// What a tab's page was judged as, for the time it's on screen.
    private struct Standing {
        let site: String
        let verdict: FocusRules.Verdict
        /// The page without its query, and when it landed: see `hop`.
        var place = ""
        var at = Date.distantPast
    }

    @ObservationIgnored private var standing: [UUID: Standing] = [:]
    /// Pages judged this session, by address: a page come back to is
    /// counted once and asked about once. In memory only.
    @ObservationIgnored private var verdicts: [String: FocusRules.Verdict] = [:]
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastTick: Date?
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var active = true
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    @ObservationIgnored private let file: FocusFile?
    /// Until a read works nothing is written, as Saved does.
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var loading = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pending: Task<Void, Never>?

    /// `directory` nil keeps nothing: the unit tests, and a seeded launch.
    init(directory: URL?) {
        // A seeded launch keeps nothing either.
        file = FocusSeed.launch == nil ? directory.map { FocusFile(url: $0.appendingPathComponent("focus.json")) } : nil
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.woke() }
            },
            center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.slept() }
            },
        ]
    }

    // MARK: - starting and ending

    /// False for a goal with nothing in it.
    @discardableResult
    func start(goal: String, length: FocusSession.Length) -> Bool {
        guard let made = FocusSession(goal: goal, length: length, now: clock()) else { return false }
        adopt(made)
        // The summary before it goes: one is kept at a time.
        last = nil
        changed()
        // The page already open counts, but it was there first: it isn't asked about.
        if let tab = onScreen(), let url = tab.url, ["http", "https"].contains(url.scheme?.lowercased()) {
            landed(tab, url, asks: false)
        }
        return true
    }

    /// Stopped by hand: the summary is the caller's to show.
    func end() {
        finish(byItself: false)
    }

    /// The last summary, gone now rather than in a week. The toast gives
    /// it back, unless another session has started by then.
    func forget() {
        guard let gone = last else { return }
        last = nil
        changed()
        offer("Summary forgotten.", Toaster.Offer(title: "Undo") { [weak self] in
            guard let self, !isOn, last == nil else { return }
            last = gone
            changed()
        })
    }

    private func adopt(_ running: FocusSession) {
        session = running
        standing = [:]
        verdicts = [:]
        prompt = nil
        isOn = true
        lastTick = clock()
        refreshMark()
        run()
    }

    private func finish(byItself: Bool) {
        guard var running = session else { return }
        running.end(at: clock())
        session = nil
        isOn = false
        mark = nil
        halt()
        withAnimation(Motion.calm(Motion.settle)) { prompt = nil }
        last = running
        changed()
        guard byItself else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        offer("Focus is over.", Toaster.Offer(title: "Summary") { [weak self] in self?.showSummary() })
    }

    // MARK: - what's shown of it

    /// The session running, so far, or the last one ended.
    var report: (summary: FocusSummary, running: Bool)? {
        if let session { return (FocusSummary(session, now: clock()), true) }
        return last.map { (FocusSummary($0), false) }
    }

    /// "18 min left", or for one with no end how long it's run.
    var status: String? {
        guard let session else { return nil }
        // Rounded up, as the mark is: 25 min left at the start, 1 min to the end.
        if let left = session.remaining(at: clock()) { return "\(FocusSummary.span((left / 60).rounded(.up) * 60)) left" }
        return "\(FocusSummary.span(clock().timeIntervalSince(session.started))) so far"
    }

    /// The prompt, when it's about the page `tab` is showing now.
    func prompt(on tab: Tab) -> Prompt? {
        guard let prompt, prompt.tab == tab.id, tab.failure == nil, Focus.site(of: tab) == prompt.site else { return nil }
        return prompt
    }

    /// The wedge empties a minute at a time; one with no end shows a dot.
    private func refreshMark() {
        guard let session else { return }
        var next = FocusMark.State.open
        if let due = session.due, let left = session.remaining(at: clock()) {
            let whole = max(1, due.timeIntervalSince(session.started))
            next = .left(min(1, (left / 60).rounded(.up) * 60 / whole))
        }
        if mark != next { mark = next }
    }

    // MARK: - judging pages

    /// A web page finished loading in an everyday tab (Tabs.landed).
    func landed(_ tab: Tab, _ url: URL, asks: Bool = true) {
        guard let running = session, tab.space == nil, let host = url.host(), !host.isEmpty else { return }
        let place = Focus.site(host)
        let key = Focus.key(url)
        if verdicts[key] == nil, let hop = hop(tab, url) { verdicts[key] = hop }
        if let known = verdicts[key] { return settle(tab, url, place, known, asks: asks) }
        let page = FocusRules.Page(url: url, title: tab.title)
        let judge = judge
        let engine = Focus.engine()
        let excerpt: @MainActor @Sendable () async -> String = { [weak tab] in await tab?.excerpt() ?? "" }
        Task { [weak self, weak tab] in
            let ruling = await judge.rule(on: page, goal: running.goal, engine: engine, known: running.known, excerpt: excerpt)
            // Another session by now, or none: the answer is nobody's.
            guard let self, let tab, session?.started == running.started else { return }
            if verdicts[key] == nil {
                verdicts[key] = ruling.verdict
                session?.judged(site: place, ruling.verdict, feeds: judge.feeds)
                changed()
            }
            settle(tab, url, place, ruling.verdict, asks: asks)
        }
    }

    /// The tab's page is this kind from now, and an off-topic one asks,
    /// if it's still the page there and its site hasn't been let through.
    private func settle(_ tab: Tab, _ url: URL, _ place: String, _ verdict: FocusRules.Verdict, asks: Bool) {
        // Moved to another site while it was being judged: that page will say for itself.
        guard Focus.site(of: tab) == place else { return }
        standing[tab.id] = Standing(site: place, verdict: verdict, place: Focus.place(url), at: clock())
        let asking = verdict == .off && asks && session?.asks(about: place) == true ? Prompt(tab: tab.id, site: place) : nil
        // The tab's question follows its page: one that's on topic takes it down.
        guard asking != nil || prompt?.tab == tab.id else { return }
        withAnimation(Motion.calm(Motion.settle)) { prompt = asking }
        // VoiceOver goes to the question, which has taken the page's place.
        if asking != nil { UIAccessibility.post(notification: .screenChanged, argument: nil) }
    }

    /// Save for later: the page goes to Saved, unread, so "Read later" has
    /// it, and leaves the screen. The toast offers it back.
    func saveForLater() {
        guard let prompt, let saved, let tab = tab(prompt.tab), let url = tab.url else { return openAnyway() }
        let had = saved.contains(url)
        guard let page = saved.save(url, title: tab.title) else { return openAnyway() }
        session?.shelved(page.id)
        // Its address as it stands now is the same page: brought back, it isn't counted again.
        verdicts[Focus.key(url)] = .off
        let back = leave(tab)
        withAnimation(Motion.calm(Motion.settle)) { self.prompt = nil }
        changed()
        offer("Saved to Read later.", Toaster.Offer(title: "Undo") { [weak self] in
            if !had { saved.remove(page.id) }
            self?.session?.unshelved(page.id)
            // Back where it was, by choice now: not asked about again.
            self?.session?.allowed(site: prompt.site)
            self?.changed()
            back()
        })
    }

    /// Open anyway: the page stays, and its site isn't asked about again
    /// this session. It still counts as off topic.
    func openAnyway() {
        guard let prompt else { return }
        session?.allowed(site: prompt.site)
        withAnimation(Motion.calm(Motion.settle)) { self.prompt = nil }
        changed()
    }

    // MARK: - time

    private func run() {
        halt()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.2
        // In the common modes, so a page being scrolled is still counted.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func halt() {
        timer?.invalidate()
        timer = nil
    }

    /// Once a second while a session runs: the time since the last tick
    /// goes to whatever kind of page is on screen, and a session past due
    /// ends. A gap of more than a few seconds was time away, and is nobody's.
    func tick() {
        let now = clock()
        guard var running = session else { return halt() }
        if running.isDue(at: now) { return finish(byItself: true) }
        defer { lastTick = now }
        if let prompt, tab(prompt.tab).flatMap(Focus.site(of:)) != prompt.site { self.prompt = nil }
        refreshMark()
        guard active, let lastTick else { return }
        let gap = now.timeIntervalSince(lastTick)
        guard gap > 0, gap <= 5, let tab = onScreen(), let stand = standing[tab.id], prompt?.tab != tab.id,
              Focus.site(of: tab) == stand.site else { return }
        running.spent(gap, site: stand.site, stand.verdict)
        session = running
        ticks += 1
        if ticks % 30 == 0 { changed() }
    }

    private func woke() {
        active = true
        lastTick = clock()
        if !loaded { Task { await load() } }
        tick()
    }

    private func slept() {
        tick()
        active = false
    }

    // MARK: - the file

    /// Reads what was kept: a session still in time goes on, one that came
    /// due while the app was closed is the last one now. Failing leaves
    /// `loaded` false, and waking tries again.
    func load() async {
        guard !loaded, !loading else { return }
        if let seed = FocusSeed.launch { return await plant(seed) }
        guard let file else { return }
        loading = true
        defer { loading = false }
        guard var record = try? await file.read() else { return }
        let read = record
        record.tidy(now: clock())
        loaded = true
        // One started before the read finished stands.
        guard session == nil else { return changed() }
        if last == nil { last = record.last }
        if let running = record.current {
            adopt(running)
        } else if read.current != nil {
            offer("Focus ended while you were away.", Toaster.Offer(title: "Summary") { [weak self] in self?.showSummary() })
        }
        if record != read { changed() }
    }

    /// Writes now, for when the app goes to the background.
    func flush() async {
        pending?.cancel()
        await save()
    }

    /// A moment after a change, as Saved does.
    private func changed() {
        generation += 1
        guard loaded, file != nil, pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.save()
        }
    }

    private func save() async {
        pending = nil
        guard loaded, let file else { return }
        try? await file.write(FocusRecord(current: session, last: last), generation: generation)
    }

    /// The launch's made-up session. Its shelf is real saved pages, in a
    /// library that's made up too (`-FieldSeedSaved`), or it's empty.
    private func plant(_ seed: FocusSeed) async {
        loaded = true
        var later: [UUID] = []
        if seed == .ended, let saved, SavedStore.launchSeed > 0 {
            while !saved.isLoaded { try? await Task.sleep(for: .milliseconds(20)) }
            later = FocusSeed.shelf.compactMap { saved.save($0.0, title: $0.1)?.id }
        }
        let record = seed.record(now: clock(), later: later)
        last = record.last
        if let running = record.current { adopt(running) }
    }

    /// A page that loads itself again a moment later with another query (a
    /// redirect that adds a token, a sign-in bounce) is the same page: its
    /// verdict, and not counted twice.
    private func hop(_ tab: Tab, _ url: URL) -> FocusRules.Verdict? {
        guard let stand = standing[tab.id], stand.place == Focus.place(url),
              clock().timeIntervalSince(stand.at) < 3 else { return nil }
        return stand.verdict
    }

    // MARK: - rules of thumb

    /// A page's address without its query or fragment.
    static func place(_ url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        parts.query = nil
        parts.fragment = nil
        return parts.string ?? url.absoluteString
    }

    /// A page's address as it's remembered for the session: no fragment.
    static func key(_ url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        parts.fragment = nil
        return parts.string ?? url.absoluteString
    }

    static func site(_ host: String) -> String {
        GuardRules.bundled.site(of: host)
    }

    /// The site of the page a tab is on, if it's on one.
    static func site(of tab: Tab) -> String? {
        tab.url?.host().map(site)
    }

    /// The search template chosen in Settings.
    static func engine(_ defaults: UserDefaults = .standard) -> String {
        let engine = defaults.string(forKey: "engine").flatMap(Engine.init(rawValue:)) ?? .standard
        return engine.template(custom: defaults.string(forKey: "engine.custom") ?? "")
    }
}

/// focus.json, read and written one thing at a time and never on the main
/// thread. A write older than the last one written is dropped.
actor FocusFile {
    let url: URL
    private var written = 0

    init(url: URL) { self.url = url }

    func read() throws -> FocusRecord {
        try FocusRecord.load(from: url)
    }

    func write(_ record: FocusRecord, generation: Int) throws {
        guard generation > written else { return }
        try record.save(to: url)
        written = generation
    }
}

extension Tab {
    /// The start of the page's text, for Focus's model: read in Field's
    /// own world, handed to the model on the phone, and never kept.
    func excerpt() async -> String {
        guard let web else { return "" }
        let text = try? await web.evaluateJavaScript(
            "(document.body && document.body.innerText || '').slice(0, 2000)", contentWorld: Tab.world)
        return text as? String ?? ""
    }
}
