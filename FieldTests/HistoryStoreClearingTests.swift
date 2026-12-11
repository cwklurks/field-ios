// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation
@testable import FieldKit
import Testing
@testable import Field

/// Clear History and the History screen's delete, on disk: written at once,
/// never brought back by a save that was waiting, and kept to when the file
/// is read late.
@Suite(.serialized)
struct HistoryStoreClearingTests {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("HistoryStoreClearingTests-\(UUID().uuidString)", isDirectory: true)
    var file: URL { directory.appendingPathComponent("history.json") }
    var searchesFile: URL { directory.appendingPathComponent("searches.json") }
    let lastWeek = Date.now.addingTimeInterval(-7 * 86_400)
    let anHourAgo = Date.now.addingTimeInterval(-3_600)

    func url(_ text: String) -> URL { URL(string: text)! }

    func onDisk() throws -> History { try History.load(from: file) }

    func store(wait: Duration = .seconds(60)) -> HistoryStore {
        let defaults = UserDefaults(suiteName: "HistoryStoreClearingTests-\(UUID().uuidString)")!
        return HistoryStore(directory: directory, defaults: defaults, wait: wait, seed: 0)
    }

    func clean() { try? FileManager.default.removeItem(at: directory) }

    @Test func clearingWritesAtOnceAndAWaitingSaveDoesNotUndoIt() async throws {
        defer { clean() }
        let history = store(wait: .milliseconds(300))
        await history.load()
        history.visited(url("https://example.com/a"), title: "A")
        history.searched("swift charts")
        await history.forget(since: .distantPast)
        #expect(history.history.everything().isEmpty)
        #expect(history.searches.isEmpty)
        #expect(try onDisk().everything().isEmpty)
        #expect(try Searches.load(from: searchesFile).isEmpty)

        try await Task.sleep(for: .milliseconds(600))
        #expect(try onDisk().everything().isEmpty)
        #expect(await history.file.writes == 1)
    }

    @Test func aRangeLeavesWhatCameBefore() async throws {
        defer { clean() }
        var before = History()
        before.record(url("https://old.example/a"), title: "Old", now: lastWeek)
        try before.save(to: file)
        let history = store()
        await history.load()
        history.visited(url("https://new.example/b"), title: "New")
        await history.forget(since: anHourAgo)
        #expect(try onDisk().everything().map(\.key) == ["old.example/a"])
    }

    @Test func clearedBeforeTheFileIsReadIsClearedOnceItIs() async throws {
        defer { clean() }
        var before = History()
        before.record(url("https://old.example/a"), title: "Old", now: lastWeek)
        before.record(url("https://recent.example/b"), title: "Recent", now: .now)
        try before.save(to: file)
        var asked = Searches()
        asked.record("swift charts", now: lastWeek)
        asked.record("swift concurrency", now: .now)
        try asked.save(to: searchesFile)

        let history = store()
        history.visited(url("https://early.example/c"), title: "Early")
        history.searched("swift testing")
        await history.forget(since: anHourAgo)
        history.visited(url("https://after.example/d"), title: "After")
        await history.load()

        #expect(Set(history.history.everything().map(\.key)) == ["old.example/a", "after.example/d"])
        #expect(history.searches.count == 1)
        await history.flush()
        #expect(Set(try onDisk().everything().map(\.key)) == ["old.example/a", "after.example/d"])
        #expect(try Searches.load(from: searchesFile).count == 1)
    }

    @Test func clearingPastSearchesAloneStillWaitsForTheFile() async throws {
        defer { clean() }
        var asked = Searches()
        asked.record("swift charts", now: lastWeek)
        try asked.save(to: searchesFile)
        let history = store()
        history.forgetSearches()
        await history.load()
        #expect(history.searches.isEmpty)
    }

    @Test func onePageGoesFromTheList() async throws {
        defer { clean() }
        let history = store()
        await history.load()
        history.visited(url("https://example.com/a"), title: "A")
        history.visited(url("https://example.org/b"), title: "B")
        history.forget("example.com/a")
        #expect(history.history.everything().map(\.key) == ["example.org/b"])
        await history.flush()
        #expect(try onDisk().everything().map(\.key) == ["example.org/b"])
    }
}
