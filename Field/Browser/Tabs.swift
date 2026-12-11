import FieldKit
import SwiftUI
import UIKit
import WebKit
import os

/// Every tab, which one is on screen, and what was closed. Most tabs are
/// asleep: only the one on screen and the couple used just before it keep a
/// web view (see Sleep). The pictures that stand in for the rest are in
/// Snapshots; what's open is saved to session.json a moment after it changes.
///
/// The motion (the grid opening from the page, the carousel under the bar)
/// is the Stage's; this is the list it moves.
@MainActor @Observable final class Tabs {
    private(set) var all: [Tab]
    private(set) var current: Tab
    /// Where a tab opened beside this one is going, while it slides in:
    /// the bar says it at once, as Go does, not the old tab's host.
    private(set) var arriving: URL?
    /// A window's tab on its way in (openWindow), until it lands or the
    /// slide is called off.
    @ObservationIgnored private weak var incoming: Tab?
    /// What the grid keeps just over its row (the stale banner), for a toast
    /// to sit above.
    var overRow: CGFloat = 0
    /// Tidy's groups, in the grid's order; only ones some tab is in.
    private(set) var groups: [Session.Group] = []
    /// The tab grid is up, or on its way up.
    private(set) var gridShown = false
    @ObservationIgnored private(set) var closed = RecentlyClosed<Session.Entry>()

    @ObservationIgnored let snapshots: Snapshots
    /// Where each tab was when its picture was taken (see SpotMarks).
    @ObservationIgnored let spots = SpotMarks()
    @ObservationIgnored let store: SessionStore
    /// Draws all of this. Nil in the unit tests, where nothing moves.
    @ObservationIgnored weak var stage: Stage?
    /// Private's, when these are its tabs: every tab made here gets it.
    @ObservationIgnored weak var space: PrivateSpace? {
        didSet { all.forEach { $0.space = space } }
    }
    /// Automatic Tidy, for your everyday tabs; Private's never have one.
    @ObservationIgnored var tidy: AutoTidy?
    /// Hooked up to every tab.
    @ObservationIgnored var announce: (String) -> Void = { _ in }
    @ObservationIgnored var offer: (String, Toaster.Offer) -> Void = { _, _ in }
    @ObservationIgnored var committed: () -> Void = {}
    @ObservationIgnored var finished: (URL) -> Void = { _ in }
    @ObservationIgnored var landed: (Tab, URL) -> Void = { _, _ in }
    /// A link kept for later from a tab's long-press menu.
    @ObservationIgnored var readLater: (URL, String) -> Void = { _, _ in }
    /// A new blank tab is shown and wants the field.
    @ObservationIgnored var openField: () -> Void = {}
    /// The bar, which only the Stage fades, as the grid comes and goes (see
    /// Stage.showBar). Set by the bar itself.
    @ObservationIgnored weak var chrome: UIView? {
        didSet { if barHeld { chrome?.alpha = 0 } }
    }
    /// The bar waits for the page at launch, when the page's picture is
    /// late, rather than showing over a blank page (see Stage.place).
    @ObservationIgnored var barHeld = false {
        didSet { chrome?.alpha = barHeld ? 0 : 1 }
    }
    /// The first frame is up, and tabs may be woken (see Browser.start).
    @ObservationIgnored var started = false
    /// Saving battery makes the sleep policy stricter (Sleep).
    @ObservationIgnored var power = Power.shared
    @ObservationIgnored private var idling: Task<Void, Never>?

    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init(history: HistoryStore, restoring shape: Session.Shape, store: SessionStore, snapshots: Snapshots) {
        self.history = history
        self.store = store
        self.snapshots = snapshots
        let restored = shape.tabs.map { Tab(history: history, entry: $0) }
        let list = restored.isEmpty ? [Tab(history: history)] : restored
        all = list
        groups = shape.groups
        current = list[restored.isEmpty ? 0 : shape.active]
        all.forEach(wire)
        current.show()
        observers = [
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.memoryShort() }
            },
        ]
    }

    /// The tabs the app starts with: the last session, or for the perf tests
    /// (`-FieldSeedTabs N`, `-FieldOpen <url>`) made-up tabs that never touch
    /// the user's session or pictures. `-FieldSeedTabs 0` alone is one blank
    /// tab and no session, for a launch that must start from nothing.
    static func launch(history: HistoryStore) -> Tabs {
        let caches = URL.cachesDirectory.appending(path: "Field", directoryHint: .isDirectory)
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        let seeding = arguments["FieldSeedTabs"] != nil
        let seed = seeding ? max(0, UserDefaults.standard.integer(forKey: "FieldSeedTabs")) : 0
        let opening = (arguments["FieldOpen"] as? String).flatMap { URL(string: $0) }
        guard !seeding, opening == nil else {
            let seedDirectory = caches.appending(path: "Seed", directoryHint: .isDirectory)
            // Last run's pictures; only ever the perf tests', so here and now is fine.
            try? FileManager.default.removeItem(at: seedDirectory)
            let snapshots = Snapshots(directory: seedDirectory)
            // `-FieldSeedTidy YES`: real-looking pages for Tidy, some untouched for weeks.
            var entries = UserDefaults.standard.bool(forKey: "FieldSeedTidy") ? Tabs.seedTidy() : Tabs.seed(seed)
            let drawn = entries.count
            if let opening { entries.append(Session.Entry(url: opening.absoluteString, title: "")) }
            let tabs = Tabs(history: history, restoring: Session.Shape(tabs: entries, active: entries.count - 1),
                            store: SessionStore(directory: nil), snapshots: snapshots)
            tabs.drawSeedPictures(entries.prefix(drawn))
            return tabs
        }
        let store = SessionStore(directory: URL.applicationSupportDirectory.appending(path: "Field", directoryHint: .isDirectory))
        let snapshots = Snapshots(directory: caches.appending(path: "Snapshots", directoryHint: .isDirectory))
        // Unreadable (before the first unlock) is a blank tab for now, and
        // the file and its pictures are left as they are for next time.
        let read = store.read()
        let tabs = Tabs(history: history, restoring: read ?? Session.Shape(), store: store, snapshots: snapshots)
        if let read {
            // On its way now, for the first frame (see Stage.place).
            if tabs.current.url != nil { snapshots.prefetch(tabs.current.id) }
            snapshots.prune(keeping: Set(read.tabs.map(\.id)))
        }
        return tabs
    }

    var index: Int { all.firstIndex { $0 === current } ?? 0 }

    var shape: Session.Shape {
        Session.Shape(tabs: all.map(\.entry), active: index, groups: groups)
    }

    /// Which tab is in which group, as Tidy reads and sets it. Read from
    /// the tabs, not their entries, which the grid can't wait for.
    var grouping: Session.Grouping {
        Session.Grouping(groups: groups, membership: Dictionary(
            all.compactMap { tab in tab.group.map { (tab.id, $0) } }, uniquingKeysWith: { first, _ in first }))
    }

    /// Tidy's Apply, Undo or Ungroup: every tab's group at once. A group
    /// left with no tabs goes; the grid moves its cards into place.
    func regroup(_ grouping: Session.Grouping) {
        tidy?.regrouping(to: grouping)
        let known = Set(grouping.groups.map(\.id))
        for tab in all { tab.group = grouping.membership[tab.id].flatMap { known.contains($0) ? $0 : nil } }
        let used = Set(all.compactMap(\.group))
        groups = grouping.groups.filter { used.contains($0.id) }
        stage?.regrouped()
        changed()
    }

    /// A group's new name.
    func rename(_ group: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = groups.firstIndex(where: { $0.id == group }) else { return }
        groups[i].name = name
        stage?.regrouped()
        changed()
    }

    /// The tab `step` places along, if there is one.
    func neighbour(by step: Int) -> Tab? {
        let i = index + step
        return all.indices.contains(i) ? all[i] : nil
    }

    // MARK: - what the bar asks for

    /// The page shrinks into its card, and the grid comes up around it.
    func showGrid() {
        guard !gridShown else { return }
        gridShown = true
        stage?.openGrid()
    }

    /// A card grows into the page: `tab`'s, or the current one's. `now`:
    /// no motion, for a grid that's off screen (a link from another app,
    /// while Private is in front).
    func hideGrid(selecting tab: Tab? = nil, now: Bool = false) {
        guard gridShown else { return }
        gridShown = false
        let tab = tab ?? current
        if let stage { stage.closeGrid(selecting: tab, now: now) } else { select(tab) }
    }

    /// The grid's + : a blank page and the field, as the grid goes.
    func newTabFromGrid() {
        let tab = newTab()
        gridShown = false
        if let stage { stage.closeGrid(selecting: tab, field: true) } else { openField() }
    }

    /// Swiping sideways on the bar: the page follows the finger `dx` points
    /// from where it came down, with the tabs either side beside it.
    func track(_ dx: CGFloat) { stage?.track(dx) }

    /// The finger lifted, going `velocity` points a second sideways: the
    /// page springs on to the next tab or back, with that speed.
    func release(velocity: CGFloat) { stage?.release(velocity: velocity) }

    /// One tab along (+1) or back (-1), sliding as if swiped.
    func switchTab(by step: Int) {
        if let stage { stage.switchTab(by: step) } else if let tab = neighbour(by: step) { select(tab) }
    }

    /// A swipe on the bar has set off `step` tabs along (0 for back where
    /// it was): the bar says that tab's host from now, as Go does, not once
    /// the spring has landed. A tab with no address yet (a popup still on
    /// its way) leaves what's there.
    func heading(by step: Int) {
        arriving = step == 0 ? nil : neighbour(by: step)?.url ?? arriving
        if step == 0 { incoming = nil }
    }

    // MARK: - the list

    /// Puts `tab` on screen, as far as the list goes; the Stage places its
    /// web view, waking it if it sleeps.
    func select(_ tab: Tab) {
        arriving = nil
        incoming = nil
        guard tab !== current else { return }
        current.visible = false
        // Last on screen now, which is what the idle time counts from.
        current.seen = .now
        current = tab
        tab.show()
        changed()
        sleepIdle(.normal)
    }

    @discardableResult
    func newTab(_ url: URL? = nil) -> Tab {
        leaving()
        let tab = Tab(history: history)
        wire(tab)
        if let url { tab.load(url) }
        all.append(tab)
        select(tab)
        return tab
    }

    /// A page opened next to this one, sliding in as if swiped to: a popup
    /// let through after all.
    func openBeside(_ url: URL) {
        let tab = Tab(history: history)
        wire(tab)
        tab.load(url)
        all.insert(tab, at: index + 1)
        changed()
        arriving = url
        switchTab(by: 1)
    }

    /// A window `opener`'s page opened on a tap (a sign-in): a tab beside
    /// it, sliding in as if swiped to, around the web view WebKit asked
    /// for. That's made now, with WebKit's configuration, which is what
    /// ties the two pages together. Nil, and no tab, unless its page is the
    /// one on screen and at rest: a second window from the same tap isn't.
    func openWindow(from opener: Tab, with configuration: WKWebViewConfiguration, heading url: URL?) -> WKWebView? {
        guard opener === current, !gridShown, incoming == nil else { return nil }
        let tab = Tab(history: history)
        wire(tab)
        tab.opener = opener
        tab.build(with: configuration)
        all.insert(tab, at: index + 1)
        changed()
        arriving = url?.host() == nil ? nil : url
        incoming = tab
        switchTab(by: 1)
        return tab.web
    }

    func close(_ tab: Tab) {
        close(tab, keepingPictures: false)
    }

    /// Tabs closed together (the stale ones, never the one on screen): each
    /// goes to Recently Closed as one closed alone does, and the Undo
    /// returned brings back every one, however many, where it was. Recently Closed holds 20; the
    /// pictures of those it lets go stay until the next launch prunes them,
    /// for the Undo.
    func close(all gone: [Tab]) -> () -> Void {
        let places = all.enumerated().filter { _, tab in gone.contains { $0 === tab } }.map { ($0.offset, $0.element.entry) }
        for tab in gone { close(tab, keepingPictures: true) }
        return { [weak self] in
            guard let self else { return }
            for (index, entry) in places {
                if let position = closed.items.firstIndex(where: { $0.id == entry.id }) { closed.remove(at: position) }
                let tab = Tab(history: history, entry: entry)
                wire(tab)
                all.insert(tab, at: min(index, all.count))
            }
            changed()
        }
    }

    private func close(_ tab: Tab, keepingPictures: Bool) {
        guard let i = all.firstIndex(where: { $0 === tab }) else { return }
        // Its picture stays on disk while it can still be reopened.
        if tab.url == nil {
            snapshots.remove(tab.id)
        } else if let dropped = closed.push(tab.entry, at: i), !keepingPictures {
            snapshots.remove(dropped.id)
            spots.forget(dropped.id)
        }
        tab.sleep()
        tab.visible = false
        all.remove(at: i)
        if all.isEmpty {
            let blank = Tab(history: history)
            wire(blank)
            all = [blank]
        }
        if tab === current {
            // A window goes back to the page that opened it, if that's still here.
            current = all.first { $0 === tab.opener } ?? all[min(i, all.count - 1)]
            current.show()
        }
        changed()
    }

    /// Clear History: closed tabs can no longer be reopened, and their
    /// pictures go with them.
    func forgetClosed() {
        for entry in closed.items { snapshots.remove(entry.id) }
        closed = RecentlyClosed(cap: closed.cap)
    }

    /// A closed tab (the last, unless `position` in `closed.items` says
    /// otherwise), back in its place with its history, asleep until the Stage
    /// shows it.
    @discardableResult
    func reopen(at position: Int = 0) -> Tab? {
        guard closed.items.indices.contains(position) else { return nil }
        let last = closed.remove(at: position)
        leaving()
        let tab = Tab(history: history, entry: last.item)
        wire(tab)
        all.insert(tab, at: min(last.index, all.count))
        select(tab)
        spots.restore(tab)
        return tab
    }

    /// The address or title of a tab changed, or the list did.
    func changed() {
        store.changed { [weak self] in self?.shape ?? Session.Shape() }
    }

    func flush() async {
        await store.flush()
    }

    private func wire(_ tab: Tab) {
        tab.space = space
        tab.announce = { [weak self] in self?.announce($0) }
        tab.offer = { [weak self] in self?.offer($0, $1) }
        tab.openTab = { [weak self] in self?.openBeside($0) }
        tab.openBehind = { [weak self] in self?.openBehind($0) }
        tab.readLater = { [weak self] in self?.readLater($0, $1) }
        tab.openWindow = { [weak self, weak tab] configuration, url in
            guard let self, let tab else { return nil }
            return self.openWindow(from: tab, with: configuration, heading: url)
        }
        tab.closed = { [weak self, weak tab] in
            guard let self, let tab else { return }
            // Still on its way in: the slide turns back, as if caught.
            if tab === self.incoming { self.switchTab(by: 0) }
            self.close(tab)
        }
        tab.committed = { [weak self] in self?.committed() }
        tab.finished = { [weak self, weak tab] in
            self?.finished($0)
            if let tab { self?.tidy?.settled(tab) }
        }
        tab.landed = { [weak self] in self?.landed($0, $1) }
        tab.changed = { [weak self] in self?.changed() }
    }

    // MARK: - sleep

    /// The page on screen is about to be left from the bar, where nothing
    /// else pictured it (the grid and the carousel do when they start).
    private func leaving() {
        guard !gridShown else { return }
        capture(current)
    }

    /// Takes the tab's picture for its card, the carousel and its wake.
    func capture(_ tab: Tab) {
        Task { await spots.note(tab) }
        Task {
            guard let image = await tab.snapshot(width: Snapshots.width) else { return }
            snapshots.put(image, for: tab.id)
            stage?.pictureChanged(tab)
        }
    }

    /// Puts to sleep what the policy says should be, once each has been
    /// asked whether it holds something typed.
    func sleepIdle(_ pressure: Sleep.Pressure) {
        let candidates = all.map {
            Sleep.Tab(id: $0.id, seen: $0.seen, awake: $0.web != nil, held: $0.held)
        }
        let ids = Sleep.toSleep(candidates, active: current.id, pressure: pressure, saving: power.saving)
        sleepWhenIdle(candidates)
        for id in ids {
            guard let tab = all.first(where: { $0.id == id }) else { continue }
            Task {
                guard !(await tab.holdsTyping()), tab !== current, !tab.visible else { return }
                tab.sleep()
            }
        }
    }

    /// Saving battery: looks again once the next awake tab has been off
    /// screen too long, and only then.
    private func sleepWhenIdle(_ candidates: [Sleep.Tab]) {
        idling?.cancel()
        guard let due = Sleep.nextIdle(candidates, active: current.id, saving: power.saving) else { return }
        idling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, due.timeIntervalSinceNow) + 0.5))
            guard !Task.isCancelled else { return }
            self?.sleepIdle(.normal)
        }
    }

    /// Saving battery started or stopped (Browser).
    func powerChanged() {
        sleepIdle(.normal)
        if !power.saving { snapshots.flushPictures() }
    }

    private func memoryShort() {
        Signpost.log.emitEvent("tabs.memoryWarning")
        snapshots.trim()
        capture(current)
        sleepIdle(.warning)
    }

    // MARK: - the perf tests' tabs

    /// Each made-up page's colour, the same in its picture.
    nonisolated static func seedColour(_ i: Int) -> UIColor {
        UIColor(hue: CGFloat(i * 47 % 360) / 360, saturation: 0.45, brightness: 0.92, alpha: 1)
    }

    /// Made-up pages that open without a network, each its own colour.
    static func seed(_ count: Int) -> [Session.Entry] {
        (0..<count).map { i in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            seedColour(i).getRed(&r, green: &g, blue: &b, alpha: &a)
            let rgb = "rgb(\(Int(r * 255)),\(Int(g * 255)),\(Int(b * 255)))"
            var html = "<meta name=viewport content='width=device-width'><body style='margin:0;background:\(rgb)'><h1 style='margin:0;padding:96px 24px 0;font:600 34px -apple-system'>Tab \(i + 1)</h1>"
            // `-FieldSeedBusy YES`: each page ticks as a live score or an ad
            // does, so the power tour has something awake tabs keep doing.
            if UserDefaults.standard.bool(forKey: "FieldSeedBusy") {
                html += "<p id=n style='padding:0 24px;font:17px -apple-system'></p><script>let n=0;setInterval(()=>{document.getElementById('n').textContent=++n},100)</script>"
            }
            let url = "data:text/html," + (html.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
            return Session.Entry(url: url, title: "Seeded tab \(i + 1)")
        }
    }

    /// Twelve pages as a person might have them open, for Tidy's tours: a
    /// trip, a laptop, bread (untouched for three weeks) and mail. Only
    /// their pictures are made up.
    static func seedTidy() -> [Session.Entry] {
        let list: [(String, String, Double)] = [
            ("Lisbon (LIS) flights from London | Google Flights", "https://www.google.com/travel/flights/search?q=LHR-LIS", 1),
            ("Memmo Alfama Hotel, Lisbon – Booking.com", "https://www.booking.com/hotel/pt/memmo-alfama.html", 1),
            ("Tram 28 in Lisbon: route, tickets and tips | Time Out", "https://www.timeout.com/lisbon/things-to-do/tram-28", 2),
            ("ThinkPad X1 Carbon Gen 13 | Lenovo US", "https://www.lenovo.com/us/en/p/laptops/thinkpad/thinkpadx1/x1-carbon-gen-13", 0.5),
            ("X1 Carbon vs T14s Gen 6, which one? : r/thinkpad", "https://www.reddit.com/r/thinkpad/comments/1abc/x1_carbon_vs_t14s/", 0.6),
            ("Best trackpoint caps? : r/thinkpad", "https://www.reddit.com/r/thinkpad/comments/1abd/trackpoint_caps/", 0.6),
            ("Simple Sourdough Starter | King Arthur Baking", "https://www.kingarthurbaking.com/recipes/sourdough-starter-recipe", 20),
            ("A Beginner's Sourdough Bread Recipe | The Perfect Loaf", "https://www.theperfectloaf.com/beginners-sourdough-bread/", 20),
            ("Which size Dutch oven for a 1kg loaf? : r/Breadit", "https://www.reddit.com/r/Breadit/comments/1xyz/dutch_oven_size/", 22),
            ("Inbox (3) - Gmail", "https://mail.google.com/mail/u/0/#inbox", 0.05),
            ("Drafts - Gmail", "https://mail.google.com/mail/u/0/#drafts", 0.05),
            ("Lisbon (LIS) flights from London | Google Flights", "https://www.google.com/travel/flights/search?q=LHR-LIS&return", 6),
        ]
        return list.map { Session.Entry(url: $0.1, title: $0.0, viewed: Date.now.addingTimeInterval(-$0.2 * 86_400)) }
    }

    /// Their pictures, drawn off the main thread as a real one would be
    /// decoded: the page's own colour and heading, at half size.
    private func drawSeedPictures(_ entries: ArraySlice<Session.Entry>) {
        let list = Array(entries.enumerated()).map { ($0.offset, $0.element.id) }
        // The one on screen now, for the first frame, as a restored tab's
        // picture would be; the rest off the main thread.
        if let (i, id) = list.first(where: { $0.1 == current.id }) {
            snapshots.put(Tabs.seedPicture(i), for: id)
        }
        let rest = list.filter { $0.1 != current.id }
        Task.detached(priority: .utility) {
            let drawn = rest.map { ($0.1, Tabs.seedPicture($0.0)) }
            await MainActor.run { [drawn] in
                for (id, image) in drawn { self.snapshots.put(image, for: id) }
            }
        }
    }

    nonisolated private static func seedPicture(_ i: Int) -> UIImage {
        let size = CGSize(width: Snapshots.width, height: Snapshots.width * 2.17)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            Tabs.seedColour(i).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            ("Tab \(i + 1)" as NSString).draw(
                at: CGPoint(x: 12, y: 80),  // below the status bar, as the page draws it
                withAttributes: [.font: UIFont.systemFont(ofSize: 17, weight: .semibold)]
            )
        }
    }

    // MARK: - the long-press menu

    /// A link opened behind this tab, beside it: it stays asleep, with
    /// only its address, until it's shown.
    func openBehind(_ url: URL) {
        let tab = Tab(history: history)
        wire(tab)
        tab.load(url)
        all.insert(tab, at: index + 1)
        changed()
    }
}
