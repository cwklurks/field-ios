import Foundation
import Testing
@testable import FieldKit
@testable import Field

/// Automatic Tidy over a list of tabs with no web views: a tab that settles
/// joins the group it clearly belongs to and says so, loose tabs that share
/// a theme are offered and never moved, a page open twice is pointed out,
/// and whatever a person arranged is left alone. The engine's embedding is
/// a fake, so nothing here loads NaturalLanguage or Apple's model.
@Suite(.serialized) @MainActor
struct AutoTidyTests {
    let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("AutoTidyTests-\(UUID().uuidString)"))
    let defaults = UserDefaults(suiteName: "AutoTidyTests-\(UUID().uuidString)")!

    static let id = TidyEngineTests.id
    static let trip = Session.Group(id: id(101), name: "Lisbon trip")
    static let baking = Session.Group(id: id(102), name: "Baking")

    func entry(_ n: Int, _ title: String, _ url: String, in group: Session.Group? = nil) -> Session.Entry {
        Session.Entry(id: Self.id(n), url: url, title: title, group: group?.id)
    }

    /// Two tabs about Lisbon in a group, and after them whatever the test adds.
    func tabs(_ loose: [Session.Entry], active: Int? = nil) -> Tabs {
        let entries = [
            entry(1, "Flights to Lisbon", "https://flights.example/lis", in: Self.trip),
            entry(2, "Hotels in Alfama", "https://hotels.example/alfama", in: Self.trip),
        ] + loose
        return Tabs(history: history, restoring: Session.Shape(tabs: entries, active: active ?? 0, groups: [Self.trip, Self.baking]),
                    store: SessionStore(directory: nil), snapshots: Snapshots(directory: nil))
    }

    final class Toasts {
        var lines: [String] = []
        var last: Toaster.Offer?
    }

    /// Automatic Tidy on `tabs`, with no pause and nothing ever moving.
    func tidy(_ tabs: Tabs, saving: Bool = false, model: FakeModel? = nil, pause: Duration = .zero,
              now: @escaping () -> Date = { .now }) -> (AutoTidy, Toasts) {
        let engine = TidyEngine(model: { model }, embed: TidyEngineTests.embed, site: TidyEngineTests.site)
        let tidy = AutoTidy(tabs: tabs, engine: engine, defaults: defaults, saving: { saving }, busy: { _ in false },
                            pause: pause, now: now)
        tabs.tidy = tidy
        let toasts = Toasts()
        tabs.offer = { line, offer in
            toasts.lines.append(line)
            toasts.last = offer
        }
        return (tidy, toasts)
    }

    /// The tab goes to a new page there, and the page finishes.
    func settle(_ tab: Tab, on url: String, _ tidy: AutoTidy) async {
        tab.load(URL(string: url)!)
        tidy.settled(tab)
        await rest(tidy)
    }

    /// Until every pass on its way has run.
    func rest(_ tidy: AutoTidy) async {
        while let work = tidy.work {
            await work.value
            if tidy.work == work { break }
        }
    }

    // MARK: - placing

    @Test func aTabThatSettlesJoinsTheGroupItBelongsTo() async {
        let t = tabs([entry(3, "Lisbon tram 28", "https://tram.example/")])
        let (tidy, toasts) = tidy(t)
        await settle(t.all[2], on: "https://tram.example/28", tidy)
        #expect(t.all[2].group == Self.trip.id)
        #expect(toasts.lines == ["Added to Lisbon trip."])
        #expect(toasts.last?.title == "Undo")
    }

    @Test func aTabAboutSomethingElseStaysLoose() async {
        let t = tabs([entry(3, "Rye bread recipe", "https://rye.example/")])
        let (tidy, toasts) = tidy(t)
        await settle(t.all[2], on: "https://rye.example/r", tidy)
        #expect(t.all[2].group == nil)
        #expect(toasts.lines.isEmpty)
    }

    /// Undo is the person's word: the tab comes out, and stays out.
    @Test func undoPutsItBackForGood() async {
        let t = tabs([entry(3, "Lisbon tram 28", "https://tram.example/")])
        let (tidy, toasts) = tidy(t)
        await settle(t.all[2], on: "https://tram.example/28", tidy)
        toasts.last?.perform()
        #expect(t.all[2].group == nil)
        await settle(t.all[2], on: "https://tram.example/28/tickets", tidy)
        #expect(t.all[2].group == nil)
        #expect(toasts.lines.count == 1)
    }

    /// A reload, or a tab waking where it slept, is nothing new.
    @Test func aPageAlreadySeenIsNotLookedAtAgain() async {
        let t = tabs([entry(3, "Lisbon tram 28", "https://tram.example/28")])
        let (tidy, _) = tidy(t)
        tidy.settled(t.all[2])
        await rest(tidy)
        #expect(t.all[2].group == nil)
    }

    /// Ungrouped by hand, a tab is never put back, in this launch or the next.
    @Test func aTabUngroupedByHandIsLeftAlone() async {
        let t = tabs([entry(3, "Lisbon tram 28", "https://tram.example/", in: Self.trip)])
        let (tidy, _) = tidy(t)
        var grouping = t.grouping
        grouping.membership[Self.id(3)] = nil
        t.regroup(grouping)
        await settle(t.all[2], on: "https://tram.example/28", tidy)
        #expect(t.all[2].group == nil)

        let (next, _) = self.tidy(t)
        await settle(t.all[2], on: "https://tram.example/28/tickets", next)
        #expect(t.all[2].group == nil)
        #expect(defaults.stringArray(forKey: AutoTidy.handsKey) == [Self.id(3).uuidString])
    }

    /// Its own moves aren't a person's: a tab it placed isn't kept from it.
    @Test func whatItMovedItselfIsNotAHandsMove() async {
        let t = tabs([entry(3, "Lisbon tram 28", "https://tram.example/")])
        let (tidy, _) = tidy(t)
        await settle(t.all[2], on: "https://tram.example/28", tidy)
        #expect(defaults.stringArray(forKey: AutoTidy.handsKey) == nil)
    }

    @Test func nothingIsGroupedWhileThePhoneSavesPower() async {
        let t = tabs([entry(3, "Lisbon tram 28", "https://tram.example/"),
                      entry(4, "Sourdough starter", "https://a.example/"), entry(5, "No-knead bread", "https://b.example/"),
                      entry(6, "Rye bread recipe", "https://c.example/")])
        let (tidy, toasts) = tidy(t, saving: true)
        await settle(t.all[2], on: "https://tram.example/28", tidy)
        #expect(t.all[2].group == nil)
        #expect(tidy.offer == nil)
        #expect(toasts.lines.isEmpty)
    }

    @Test func turnedOffItDoesNothing() async {
        defaults.set(false, forKey: AutoTidy.key)
        let t = tabs([entry(3, "Lisbon tram 28", "https://tram.example/")])
        let (tidy, toasts) = tidy(t)
        await settle(t.all[2], on: "https://tram.example/28", tidy)
        #expect(t.all[2].group == nil)
        #expect(toasts.lines.isEmpty)
        #expect(tidy.banner() == nil)
    }

    /// Private's tabs have no automatic Tidy, and one handed a private tab reads nothing of it.
    @Test func privateTabsAreNeverRead() async {
        let space = PrivateSpace()
        let secret = space.open()
        #expect(secret.tidy == nil)

        let t = tabs([entry(3, "Lisbon tram 28", "https://tram.example/")])
        let (tidy, toasts) = tidy(t)
        t.all[2].space = space
        await settle(t.all[2], on: "https://tram.example/28", tidy)
        #expect(t.all[2].group == nil)
        #expect(toasts.lines.isEmpty)
        #expect(tidy.work == nil)
    }

    /// Through a real page: it loads, its title arrives, and the tab joins.
    @Test func aRealPageSettlesAndIsPlaced() async throws {
        let server = try await PrivateServer.start { _, _ in
            .init(body: "<!doctype html><title>Lisbon flights and hotel</title><p>Lisbon</p>")
        }
        defer { server.stop() }
        let t = tabs([entry(3, "", "")], active: 2)
        let (_, toasts) = tidy(t, pause: .milliseconds(50))
        t.current.load(server.url.appending(path: "lisbon"))
        t.current.build()
        for _ in 0..<100 where t.current.group == nil { try await Task.sleep(for: .milliseconds(100)) }
        #expect(t.current.group == Self.trip.id)
        #expect(toasts.lines == ["Added to Lisbon trip."])
    }

    @Test func theToastSaysWhereTabsWent() {
        #expect(AutoTidy.line([Self.trip]) == "Added to Lisbon trip.")
        #expect(AutoTidy.line([Self.trip, Self.trip]) == "Added 2 tabs to Lisbon trip.")
        #expect(AutoTidy.line([Self.trip, Self.baking, Self.trip]) == "Added 3 tabs to groups.")
    }

    // MARK: - offering a group

    var bread: [Session.Entry] {
        [entry(4, "Sourdough starter", "https://a.example/"), entry(5, "No-knead bread", "https://b.example/"),
         entry(6, "Rye bread recipe", "https://c.example/")]
    }

    /// Three loose tabs alike are offered as a group, and not one is moved.
    @Test func looseTabsThatShareAThemeAreOffered() async {
        let t = tabs(bread)
        let (tidy, toasts) = tidy(t)
        await settle(t.all[4], on: "https://c.example/rye", tidy)
        #expect(Set(tidy.offer?.ids ?? []) == Set([4, 5, 6].map(Self.id)))
        #expect(t.all.dropFirst(2).allSatisfy { $0.group == nil })
        #expect(toasts.lines.isEmpty)
        #expect(tidy.banner()?.key.hasPrefix("offer ") == true)
    }

    @Test func twoAlikeAreNotEnough() async {
        let t = tabs(Array(bread.prefix(2)))
        let (tidy, _) = tidy(t)
        await settle(t.all[3], on: "https://b.example/bread", tidy)
        #expect(tidy.offer == nil)
    }

    /// The grid opening is enough to look: no page has to load first.
    @Test func theGridOpeningLooksForAnOffer() async {
        let t = tabs(bread)
        let (tidy, _) = tidy(t)
        #expect(tidy.banner() == nil)
        await rest(tidy)
        #expect(tidy.offer?.ids.count == 3)
    }

    /// Not now: the offer goes, its tabs are never offered again, and no
    /// other offer is made that day.
    @Test func notNowIsRemembered() async {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let more = [entry(7, "Bread flour guide", "https://d.example/"), entry(8, "Sourdough discard ideas", "https://e.example/"),
                    entry(9, "Bread scoring patterns", "https://f.example/")]
        let t = tabs(bread + more)
        let (tidy, _) = tidy(t, now: { clock })
        await settle(t.all[4], on: "https://c.example/rye", tidy)
        let offered = Set(tidy.offer?.ids ?? [])
        #expect(offered.count == 6)
        // The person keeps three of them out of it by closing the offer.
        tidy.dismiss()
        #expect(tidy.offer == nil)
        #expect(Set(defaults.stringArray(forKey: AutoTidy.handsKey) ?? []) == Set(offered.map(\.uuidString)))

        await settle(t.all[5], on: "https://d.example/flour", tidy)
        #expect(tidy.offer == nil)
        clock += 21 * 3600
        await settle(t.all[6], on: "https://e.example/discard", tidy)
        #expect(tidy.offer == nil, "the tabs of an offer turned down aren't offered again")
    }

    /// A day after "Not now", other tabs can be offered.
    @Test func afterADayOtherTabsAreOffered() async {
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let code = [entry(7, "Swift concurrency", "https://g.example/"), entry(8, "Python testing", "https://h.example/"),
                    entry(9, "GitHub code review", "https://i.example/")]
        let t = tabs(bread + code)
        let (tidy, _) = tidy(t, now: { clock })
        // The one with the tab just opened is offered first.
        await settle(t.all[4], on: "https://c.example/rye", tidy)
        #expect(Set(tidy.offer?.ids ?? []) == Set([4, 5, 6].map(Self.id)))
        tidy.dismiss()

        await settle(t.all[5], on: "https://g.example/swift", tidy)
        #expect(tidy.offer == nil)
        clock += 21 * 3600
        await settle(t.all[6], on: "https://h.example/python", tidy)
        #expect(Set(tidy.offer?.ids ?? []) == Set([7, 8, 9].map(Self.id)))
    }

    /// Applied from the preview, the offer is spent, and a tab unchecked there is left alone.
    @Test func applyingSpendsTheOffer() async throws {
        let t = tabs(bread)
        let (tidy, _) = tidy(t)
        await settle(t.all[4], on: "https://c.example/rye", tidy)
        let offer = try #require(tidy.offer)
        tidy.applied([TidyGroup(name: offer.name, ids: [Self.id(4), Self.id(5)])], of: offer)
        #expect(tidy.offer == nil)
        #expect(defaults.stringArray(forKey: AutoTidy.handsKey) == [Self.id(6).uuidString])
    }

    /// An offer whose tabs have closed or been grouped is no offer.
    @Test func anOfferOutlivedByItsTabsGoes() async {
        let t = tabs(bread)
        let (tidy, _) = tidy(t)
        await settle(t.all[4], on: "https://c.example/rye", tidy)
        #expect(tidy.offer != nil)
        t.close(t.all[3])
        #expect(tidy.offer == nil)
    }

    /// With a model on the phone the rules still look first, and its name is the one offered.
    @Test func theModelNamesWhatTheRulesFound() async {
        let model = FakeModel { TidyEngineTests.byTopic($0) }
        let t = tabs(bread)
        let (tidy, _) = tidy(t, model: model)
        await settle(t.all[4], on: "https://c.example/rye", tidy)
        #expect(tidy.offer?.name == "Baking")
        #expect(model.prompts.count == 1)
    }

    @Test func theModelIsNotWokenWhenTheRulesFindNothing() async {
        let model = FakeModel { TidyEngineTests.byTopic($0) }
        let t = tabs(Array(bread.prefix(2)))
        let (tidy, _) = tidy(t, model: model)
        await settle(t.all[3], on: "https://b.example/bread", tidy)
        #expect(tidy.offer == nil)
        #expect(model.prompts.isEmpty)
    }

    // MARK: - a page open twice

    @Test func aPageOpenTwiceIsPointedOut() async {
        let t = tabs([entry(3, "Rye bread recipe", "https://rye.example/r"), entry(4, "", "")], active: 3)
        let (tidy, toasts) = tidy(t)
        await settle(t.current, on: "https://rye.example/r?utm_source=mail", tidy)
        #expect(toasts.lines == ["This page is open twice."])
        #expect(toasts.last?.title == "Close the other")

        toasts.last?.perform()
        #expect(t.all.map(\.id) == [1, 2, 4].map(Self.id))
        #expect(toasts.lines.last == "Closed 1 tab.")
        toasts.last?.perform()
        #expect(t.all.map(\.id) == [1, 2, 3, 4].map(Self.id))
    }

    /// Said once for a page, however often it's reloaded or come back to.
    @Test func aCopyIsMentionedOnce() async {
        let t = tabs([entry(3, "Rye bread recipe", "https://rye.example/r"), entry(4, "", "")], active: 3)
        let (tidy, toasts) = tidy(t)
        await settle(t.current, on: "https://rye.example/r", tidy)
        await settle(t.current, on: "https://rye.example/other", tidy)
        await settle(t.current, on: "https://rye.example/r", tidy)
        #expect(toasts.lines == ["This page is open twice."])
    }

    /// A site's front page open in two tabs is where two errands started.
    @Test func aFrontPageOpenTwiceIsNotMentioned() async {
        let t = tabs([entry(3, "Rye", "https://rye.example/"), entry(4, "", "")], active: 3)
        let (tidy, toasts) = tidy(t)
        await settle(t.current, on: "https://rye.example/", tidy)
        #expect(toasts.lines.isEmpty)
    }

    /// The copy kept takes the place the closed one had in a group.
    @Test func theOneKeptTakesTheOthersGroup() async {
        let t = tabs([entry(3, "", "")], active: 2)
        let (tidy, toasts) = tidy(t)
        await settle(t.current, on: "https://flights.example/lis", tidy)
        #expect(toasts.lines == ["This page is open twice."])
        #expect(t.current.group == nil, "a copy isn't placed until the other is closed")
        toasts.last?.perform()
        #expect(t.all.map(\.id) == [2, 3].map(Self.id))
        #expect(t.current.group == Self.trip.id)
    }
}
