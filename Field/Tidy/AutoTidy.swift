import FieldKit
import Foundation
import UIKit

/// Automatic Tidy: what Tidy does when asked, done a little at a time as
/// tabs are opened. A tab that settles on a page joins a group it clearly
/// belongs to (FieldKit's Tidy.home), and says so in a toast with Undo.
/// When three or more loose tabs share a theme the grid offers a group for
/// them, and nothing moves until its preview is applied. A page opened a
/// second time is pointed out, with a way to close the other.
///
/// It keeps its hands off whatever a person arranged: a tab grouped,
/// ungrouped or moved by hand, or in an offer that was turned down, is
/// never touched again. Only their ids are kept, in the app's defaults.
///
/// All of it is worked out on the phone, off the main thread (TidyEngine),
/// a moment after the page settles and only while nothing is moving.
/// Grouping waits in Low Power Mode. These are your everyday tabs only:
/// Private's list never has one of these, so nothing of Private's is read.
@MainActor final class AutoTidy {
    /// Settings' switch. On until it's turned off: nothing moves by itself
    /// until there's a group to move into, which only a person makes, and
    /// every move says so and can be undone.
    static let key = "tidy.auto"
    static let handsKey = "tidy.auto.hands"
    /// When offers may start again after one was turned down.
    static let restKey = "tidy.auto.rest"
    /// A day, near enough, of no offers after "Not now".
    static let rest: TimeInterval = 20 * 3600

    private(set) weak var tabs: Tabs?
    private let engine: TidyEngine
    private let defaults: UserDefaults
    private let saving: () -> Bool
    private var busy: (Tabs) -> Bool
    private let pause: Duration
    private let now: () -> Date

    private var hands: Tidy.Auto.Hands
    /// The address each tab was last looked at on: a reload, or a tab
    /// waking where it slept, is nothing new.
    private var seen: [UUID: String] = [:]
    /// Settled since the last pass.
    private var fresh: Set<UUID> = []
    /// The loose tabs as they were when an offer was last looked for.
    private var looked: Set<String> = []
    private var held: TidyGroup?
    /// Copies already pointed out, so each is said once.
    private var said: Set<String> = []
    /// The regrouping under way is this class's own, not a person's.
    private var ours = false
    private var running = false
    private var again = false
    /// The pass on its way. The tests wait on it.
    private(set) var work: Task<Void, Never>?
    private var keyboardUp = false
    private var watching: [any NSObjectProtocol] = []

    /// `saving`: the phone is short of power or hot, and grouping waits.
    /// `busy`: something is moving, and so does everything. The tests pass
    /// their own, and no pause.
    init(tabs: Tabs, engine: TidyEngine = .shared, defaults: UserDefaults = .standard,
         saving: @escaping () -> Bool = AutoTidy.savingPower,
         busy: ((Tabs) -> Bool)? = nil,
         pause: Duration = .seconds(1.2), now: @escaping () -> Date = { .now }) {
        self.tabs = tabs
        self.engine = engine
        self.defaults = defaults
        self.saving = saving
        self.pause = pause
        self.now = now
        hands = Tidy.Auto.Hands(stored: defaults.stringArray(forKey: Self.handsKey) ?? [])
        self.busy = busy ?? { _ in false }
        for tab in tabs.all {
            if let url = tab.url { seen[tab.id] = url.absoluteString }
        }
        guard busy == nil else { return }
        self.busy = { [weak self] tabs in self?.keyboardUp == true || AutoTidy.moving(tabs) }
        let center = NotificationCenter.default
        watching = [
            center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.keyboardUp = true }
            },
            center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.keyboardUp = false }
            },
        ]
        seedGroup()
        // A first look, so an offer is ready before the grid is first opened.
        schedule()
    }

    /// `-FieldSeedGroup "Lisbon trip"`: for the tours, the open tabs with
    /// the name's first word in their title start out as a group of that name.
    private func seedGroup() {
        guard let tabs, let name = defaults.string(forKey: "FieldSeedGroup"),
              let word = name.split(separator: " ").first else { return }
        let group = Session.Group(id: UUID(), name: name)
        let members = tabs.all.filter { $0.title.localizedCaseInsensitiveContains(word) }.map(\.id)
        let grouping = Session.Grouping(groups: tabs.groups + [group], membership: tabs.grouping.membership)
        regroup(grouping.adding(members, to: group.id))
    }

    /// Saving battery (Power), or a phone hot enough that iOS is already
    /// cutting back.
    nonisolated static func savingPower() -> Bool {
        let thermal = ProcessInfo.processInfo.thermalState
        return Power.lowPowerMode() || thermal == .serious || thermal == .critical
    }

    /// A finger on the page, the page coasting, the grid or the carousel
    /// on its way, or the app not in front.
    static func moving(_ tabs: Tabs) -> Bool {
        let scroll = tabs.current.web?.scrollView
        return scroll?.isTracking == true || scroll?.isDecelerating == true || tabs.stage?.moving == true
            || UIApplication.shared.applicationState != .active
    }

    var isOn: Bool { defaults.object(forKey: Self.key) as? Bool ?? true }

    // MARK: - what Tabs tells it

    /// A page finished loading in `tab`.
    func settled(_ tab: Tab) {
        guard isOn, let tabs, tabs.space == nil, tab.space == nil,
              let info = tab.info, !TidyEngine.web([info]).isEmpty else { return }
        let address = info.url.absoluteString
        guard seen[tab.id] != address else { return }
        seen[tab.id] = address
        fresh.insert(tab.id)
        schedule()
    }

    /// The grouping is about to change. Unless the change is this class's
    /// own, a person made it, and the tabs it moves are theirs from now on.
    func regrouping(to grouping: Session.Grouping) {
        guard !ours, let tabs else { return }
        let known = Set(grouping.groups.map(\.id))
        let after = Session.Grouping(groups: grouping.groups, membership: grouping.membership.filter { known.contains($0.value) })
        hands.moved(from: tabs.grouping, to: after)
        save()
    }

    // MARK: - the pass

    /// A pass a moment from now; asked again before then, the moment starts
    /// over. One already under way finishes first, then goes round again.
    private func schedule() {
        guard !running else {
            again = true
            return
        }
        work?.cancel()
        let pause = pause
        work = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            await self?.pass()
        }
    }

    private func pass() async {
        running = true
        defer {
            running = false
            if again {
                again = false
                schedule()
            }
        }
        guard await quiet(), isOn, let tabs else { return }
        let batch = fresh
        fresh = []
        // Closed tabs are forgotten.
        let open = Set(tabs.all.map(\.id))
        seen = seen.filter { open.contains($0.key) }
        let copied = pointOutCopies(among: batch)
        // The phone is saving power: the tabs wait for the Tidy button.
        guard !saving() else { return }
        await place(batch.subtracting(copied))
        await look(fresh: batch)
    }

    /// Waits until nothing is moving, for ten seconds at most.
    private func quiet() async -> Bool {
        for _ in 0..<40 {
            guard let tabs else { return false }
            if !busy(tabs) { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return false
    }

    // MARK: - placing

    private func place(_ batch: Set<UUID>) async {
        guard let tabs, !tabs.groups.isEmpty else { return }
        let homes = tabs.groups.map { group in
            Tidy.Home(id: group.id, name: group.name, members: tabs.all.filter { $0.group == group.id }.compactMap(\.info))
        }
        var moves: [(tab: UUID, group: Session.Group)] = []
        for id in batch {
            guard let info = loose(id), let home = await engine.home(for: info, among: homes) else { continue }
            // Still open, still loose and still on that page after the wait.
            guard loose(id)?.url == info.url, let group = tabs.groups.first(where: { $0.id == home }) else { continue }
            moves.append((id, group))
        }
        guard !moves.isEmpty, await quiet() else { return }
        var grouping = tabs.grouping
        for move in moves { grouping = grouping.adding([move.tab], to: move.group.id) }
        regroup(grouping)
        let moved = moves.map(\.tab)
        tabs.offer(Self.line(moves.map(\.group)), Toaster.Offer(title: "Undo") { [weak self] in self?.undo(moved) })
    }

    /// The tab, if it's open, loose and not a person's.
    private func loose(_ id: UUID) -> TabInfo? {
        guard hands.allows(id), let tab = tabs?.all.first(where: { $0.id == id }), tab.group == nil else { return nil }
        return tab.info
    }

    /// "Added to Lisbon trip", "Added 2 tabs to Lisbon trip", "Added 3 tabs to groups".
    static func line(_ groups: [Session.Group]) -> String {
        let count = groups.count
        guard let first = groups.first, groups.allSatisfy({ $0.id == first.id }) else { return "Added \(count) tabs to groups." }
        return count == 1 ? "Added to \(first.name)." : "Added \(count) tabs to \(first.name)."
    }

    /// Back out of the group, by the person's hand: it won't be moved again.
    private func undo(_ moved: [UUID]) {
        guard let tabs else { return }
        var grouping = tabs.grouping
        for tab in moved { grouping.membership[tab] = nil }
        tabs.regroup(grouping)
    }

    private func regroup(_ grouping: Session.Grouping) {
        ours = true
        tabs?.regroup(grouping)
        ours = false
    }

    // MARK: - offering a group

    /// The offer standing now: its tabs that are still open, still loose
    /// and nobody's. Under three, there's nothing left to offer.
    var offer: TidyGroup? {
        guard isOn, let tabs, let held else { return nil }
        let open = Set(tabs.all.filter { $0.group == nil }.map(\.id))
        let ids = held.ids.filter { open.contains($0) && hands.allows($0) }
        guard ids.count >= Tidy.Auto.minimum else {
            self.held = nil
            return nil
        }
        return TidyGroup(name: held.name, ids: ids)
    }

    /// The grid is up, or has changed: a look for something to offer.
    func glance() {
        guard isOn, held == nil, tabs?.space == nil else { return }
        schedule()
    }

    private func look(fresh: Set<UUID>) async {
        guard let tabs, offer == nil, now().timeIntervalSince1970 >= defaults.double(forKey: Self.restKey) else { return }
        // Not the ones about to be offered for closing.
        let stale = Set(StaleTabs.find(tabs.all.map(\.staleEntry), current: tabs.current.id).all)
        let loose = tabs.all.filter { $0.group == nil && hands.allows($0.id) && !stale.contains($0.id) }
            .sorted { ($0.viewed ?? .distantPast) > ($1.viewed ?? .distantPast) }
            .compactMap(\.info)
        let state = Set(loose.map { "\($0.id) \($0.url.absoluteString)" })
        guard loose.count >= Tidy.Auto.minimum, state != looked else { return }
        looked = state
        // Shown when the grid next opens or changes, never dropped onto one
        // that's being looked at.
        held = await engine.offer(loose, fresh: fresh)
    }

    /// "Not now": the offer goes, its tabs are left alone from now on, and
    /// no other is made for a day.
    func dismiss() {
        guard let offer else { return }
        hands.declined(offer.ids)
        save()
        held = nil
        defaults.set(now().timeIntervalSince1970 + Self.rest, forKey: Self.restKey)
        tabs?.stage?.regrouped()
    }

    /// The offer in Tidy's own preview: rename, uncheck, Apply, then Undo.
    func review() {
        guard let tabs, let offer else { return }
        let infos = offer.ids.compactMap { id in tabs.all.first { $0.id == id }?.info }
        let flow = TidyFlow(grouping: { tabs.grouping }, regroup: { tabs.regroup($0) },
                            toast: { tabs.offer($0, $1) }, announce: { tabs.announce($0) })
        TidySheets.show(offer: offer, tabs: infos, flow: flow) { [weak self] chosen in self?.applied(chosen, of: offer) }
    }

    /// Applied: the offer is spent, and a tab unchecked in it was a no.
    func applied(_ chosen: [TidyGroup], of offer: TidyGroup) {
        let kept = Set(chosen.flatMap(\.ids))
        hands.declined(offer.ids.filter { !kept.contains($0) })
        save()
        held = nil
    }

    // MARK: - a page open twice

    /// Says so when the tab on screen has settled on a page another tab
    /// has open, once for each. Returns the tabs it spoke for, which aren't
    /// placed: closing the other copy hands its group over instead.
    private func pointOutCopies(among batch: Set<UUID>) -> Set<UUID> {
        guard let tabs, !tabs.gridShown, batch.contains(tabs.current.id), let url = tabs.current.url,
              // A site's front page is where people start, not a page they've lost track of.
              url.path.count > 1 || url.query != nil else { return [] }
        let kept = tabs.current.id
        let copies = Stale.copies(of: kept, in: tabs.all.map {
            Stale.Tab(id: $0.id, url: $0.url?.absoluteString ?? "", title: $0.title, viewed: $0.viewed)
        })
        guard !copies.isEmpty, said.insert("\(kept) \(url.absoluteString)").inserted else { return [] }
        let times = copies.count + 1
        tabs.offer(times == 2 ? "This page is open twice." : "This page is open \(times) times.",
                   Toaster.Offer(title: times == 2 ? "Close the other" : "Close the others") { [weak self] in
            self?.close(copies, keeping: kept)
        })
        return [kept]
    }

    /// The other copies go to Recently Closed, with one Undo for them all.
    /// The one kept takes the group a copy was in, if it has none.
    private func close(_ copies: [UUID], keeping kept: UUID) {
        guard let tabs else { return }
        let gone = tabs.all.filter { copies.contains($0.id) && $0 !== tabs.current }
        guard !gone.isEmpty else { return }
        let group = gone.compactMap(\.group).first
        let undo = tabs.close(all: gone)
        if let group, tabs.all.first(where: { $0.id == kept })?.group == nil {
            regroup(tabs.grouping.adding([kept], to: group))
        } else {
            tabs.stage?.regrouped()
        }
        let count = gone.count
        tabs.offer("Closed \(count) \(count == 1 ? "tab" : "tabs").", Toaster.Offer(title: "Undo") { [weak tabs] in
            undo()
            tabs?.stage?.regrouped()
        })
    }

    // MARK: - what's kept

    /// The ids of open tabs, and of closed ones that can still come back.
    private func save() {
        guard let tabs else { return }
        hands.keep(only: Set(tabs.all.map(\.id)).union(tabs.closed.items.map(\.id)))
        defaults.set(hands.stored, forKey: Self.handsKey)
    }
}
