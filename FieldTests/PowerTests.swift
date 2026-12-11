import Foundation
import Testing
import UIKit
@testable import FieldKit
@testable import Field

/// Low Power Mode, as a stand-in the test turns on and off.
@MainActor final class StandInPower {
    var on: Bool
    init(_ on: Bool) { self.on = on }
    lazy var power = Power(reads: { [unowned self] in self.on })
}

/// Saving battery follows Low Power Mode: on when it turns on, off when it
/// turns off, and the app hears each change once.
@MainActor struct PowerTests {
    @Test func followsLowPowerMode() {
        let source = StandInPower(false)
        var heard: [Bool] = []
        source.power.changed = { heard.append($0) }
        #expect(!source.power.saving)
        source.on = true
        source.power.refresh()
        source.power.refresh()
        #expect(source.power.saving)
        source.on = false
        source.power.refresh()
        #expect(heard == [true, false])
    }

    @Test func startsOnWhenLowPowerModeAlreadyIs() {
        #expect(StandInPower(true).power.saving)
    }

    /// It says so once, quietly, the first time; never again after.
    @Test func tellsThePersonOnce() {
        let key = Browser.powerToldKey
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let source = StandInPower(false)
        let browser = Browser(restoring: false, power: source.power)
        source.on = true
        source.power.refresh()
        #expect(browser.toaster.text == Browser.savingToast)
        // Another launch, another turn on: nothing said.
        let later = StandInPower(false)
        let again = Browser(restoring: false, power: later.power)
        later.on = true
        later.power.refresh()
        #expect(again.toaster.text == nil)
    }

    /// A blank tab's web view isn't built ahead while saving: only Return
    /// builds it.
    @Test func noWarmUpWhileSaving() async {
        let source = StandInPower(true)
        let browser = Browser(restoring: false, power: source.power)
        browser.start()
        NotificationCenter.default.post(name: UITextField.textDidBeginEditingNotification, object: nil)
        try? await Task.sleep(for: WarmUp.quiet + .milliseconds(600))
        #expect(browser.tab.web == nil)
    }

    /// The same, not saving: the warm-up builds it once the field is quiet.
    @Test func warmsUpWhenNotSaving() async {
        let source = StandInPower(false)
        let browser = Browser(restoring: false, power: source.power)
        browser.start()
        NotificationCenter.default.post(name: UITextField.textDidBeginEditingNotification, object: nil)
        try? await Task.sleep(for: WarmUp.quiet + .milliseconds(600))
        #expect(browser.tab.web != nil)
    }
}

/// While saving, pictures of tabs are kept in memory and written once,
/// when the app goes to the background or saving stops, not on every change.
@MainActor struct SnapshotsSavingTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "SnapshotsSavingTests-\(UUID().uuidString)")

    private func picture(_ colour: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: CGSize(width: Snapshots.width, height: 40), format: format).image { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: Snapshots.width, height: 40))
        }
    }

    private func file(_ id: UUID) -> URL { directory.appendingPathComponent("\(id.uuidString).jpg") }

    private func written(_ id: UUID) async -> Bool {
        for _ in 0..<40 {
            if FileManager.default.fileExists(atPath: file(id).path) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    @Test func holdsPicturesUntilFlushed() async {
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshots = Snapshots(directory: directory)
        snapshots.holding = { true }
        let id = UUID()
        snapshots.put(picture(.red), for: id)
        snapshots.put(picture(.blue), for: id)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!FileManager.default.fileExists(atPath: file(id).path))
        #expect(snapshots.image(id) != nil)
        snapshots.flushPictures()
        #expect(await written(id))
    }

    /// A held picture still comes back from load, after memory let it go.
    @Test func loadFindsAHeldPicture() async {
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshots = Snapshots(directory: directory)
        snapshots.holding = { true }
        let id = UUID()
        snapshots.put(picture(.red), for: id)
        snapshots.trim()
        #expect(await snapshots.load(id) != nil)
    }

    @Test func writesAtOnceWhenNotSaving() async {
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshots = Snapshots(directory: directory)
        snapshots.holding = { false }
        let id = UUID()
        snapshots.put(picture(.red), for: id)
        #expect(await written(id))
    }

    /// A tab closed for good takes its held picture with it.
    @Test func removingDropsAHeldPicture() async {
        defer { try? FileManager.default.removeItem(at: directory) }
        let snapshots = Snapshots(directory: directory)
        snapshots.holding = { true }
        let id = UUID()
        snapshots.put(picture(.red), for: id)
        snapshots.remove(id)
        snapshots.flushPictures()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!FileManager.default.fileExists(atPath: file(id).path))
    }
}

/// With real web views: saving, only the tab on screen and the one used just
/// before it keep theirs.
@Suite(.serialized) @MainActor
struct TabsSavingTests {
    let history = HistoryStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("TabsSavingTests-\(UUID().uuidString)"))

    func awake(_ tabs: Tabs, until done: (Int) -> Bool) async -> Int {
        let clock = ContinuousClock()
        let end = clock.now + .seconds(3)
        var count = tabs.all.filter { $0.web != nil }.count
        while !done(count), clock.now < end {
            try? await Task.sleep(for: .milliseconds(50))
            count = tabs.all.filter { $0.web != nil }.count
        }
        return count
    }

    func tabs(saving: Bool) -> Tabs {
        let entries = (0..<5).map { Session.Entry(url: "about:blank#\($0)", title: "\($0)") }
        let tabs = Tabs(history: history, restoring: Session.Shape(tabs: entries, active: 0),
                        store: SessionStore(directory: nil), snapshots: Snapshots(directory: nil))
        tabs.power = StandInPower(saving).power
        return tabs
    }

    @Test func moreTabsSleepWhileSaving() async {
        let tabs = tabs(saving: true)
        for tab in tabs.all {
            tabs.select(tab)
            tab.build()
        }
        let settled = await awake(tabs) { $0 == 1 + Sleep.recentSaving }
        #expect(settled == 1 + Sleep.recentSaving)
        #expect(tabs.current.web != nil)
        #expect(tabs.all.suffix(2).allSatisfy { $0.web != nil })
    }

    /// Saving turning on puts the extra tabs to sleep there and then.
    @Test func turningOnSleepsTheExtraTabsAtOnce() async {
        let source = StandInPower(false)
        let tabs = tabs(saving: false)
        tabs.power = source.power
        for tab in tabs.all {
            tabs.select(tab)
            tab.build()
        }
        #expect(await awake(tabs) { $0 == 1 + Sleep.recent } == 1 + Sleep.recent)
        source.on = true
        source.power.refresh()
        tabs.powerChanged()
        #expect(await awake(tabs) { $0 == 1 + Sleep.recentSaving } == 1 + Sleep.recentSaving)
        #expect(tabs.current.web != nil)
    }
}
