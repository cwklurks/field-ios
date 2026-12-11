// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import Foundation
import Network
import Observation

/// Saved pages' copies on the phone, to read with no connection: a page
/// whole as WebKit archives it, or a PDF's own file. Each is one file in
/// the app's own folder, named for its saved page (FieldKit's OfflineCopy),
/// so the folder is the list. They're left out of the phone's backup: a
/// copy can be made again, and the list of what's saved is what matters.
///
/// A copy is made when a page is saved, and when a saved page without one
/// is next opened (Keeping). It's shown when there's no way to the site
/// (TabOffline), and goes when its saved page does. One removed by hand
/// stays removed until it's asked for again.
///
/// For Reader: `keep(_:as: .clean, for:)` takes its clean copy of an
/// article as HTML, and `copy(for:)` hands it back when it's the only one.
@MainActor @Observable final class Offline {
    static let shared = Offline()

    /// Where the copies are. The tests point it somewhere of their own.
    @ObservationIgnored var folder = URL.applicationSupportDirectory.appending(path: "Field/Offline", directoryHint: .isDirectory)

    private(set) var shelf = OfflineShelf()
    /// Saved pages whose copy is being made now.
    private(set) var keeping: Set<UUID> = []
    /// Saved pages whose copy was removed by hand: none is made again
    /// until it's asked for. Each is an empty file beside the copies.
    private(set) var declined: Set<UUID> = []
    /// Copies asked for by hand, to say so once they're made.
    @ObservationIgnored private var wanted: Set<UUID> = []
    /// The saved pages the copies belong to: the browser's.
    @ObservationIgnored weak var saved: SavedStore?
    /// False with no network at all, by the phone's own account. A network
    /// that's there but leads nowhere shows as a load that fails.
    @ObservationIgnored var reachable = true
    /// Saved pages asked for as their copy, each for the one load that follows.
    @ObservationIgnored private var asked: Set<UUID> = []
    @ObservationIgnored private let monitor = NWPathMonitor()

    /// A page bigger than this isn't copied: it's a film, not something to read.
    nonisolated static let most = 150_000_000
    /// What a declined page's marker ends in.
    private nonisolated static let off = "off"
    /// Everything done to the folder, in the order it was asked for.
    private nonisolated static let disk = DispatchQueue(label: "com.connork.field.offline", qos: .utility)

    /// A saved page's copy, and where its file is.
    struct Kept {
        let page: SavedPage
        let copy: OfflineCopy
        let file: URL
    }

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let reachable = path.status != .unsatisfied
            Task { @MainActor in self?.reachable = reachable }
        }
        monitor.start(queue: DispatchQueue(label: "com.connork.field.offline.path", qos: .utility))
    }

    // MARK: - reading

    /// What's in the folder, read off the main thread. Copies whose saved
    /// page is gone go, once what's saved has really been read.
    func load(for saved: SavedStore) async {
        // The first browser's, and only its: the copies are named for its pages.
        if self.saved == nil { self.saved = saved }
        let folder = folder
        let (found, declined) = await onDisk { Offline.read(folder) }
        // Whatever was kept while the folder was being read is newer.
        var shelf = OfflineShelf(found)
        self.shelf.copies.values.joined().forEach { shelf.add($0) }
        self.shelf = shelf
        self.declined.formUnion(declined)
        guard self.saved === saved, saved.isLoaded, !saved.isSeeded else { return }
        let pages = Set(saved.saved.pages.map(\.id))
        remove(Set(shelf.orphans(keeping: pages).map(\.id)).union(self.declined.subtracting(pages)))
    }

    func copy(for page: SavedPage) -> Kept? {
        guard let copy = shelf.copy(for: page.id) else { return nil }
        return Kept(page: page, copy: copy, file: file(for: copy))
    }

    /// The copy of the saved page at an address, if it's saved and has one.
    func copy(for url: URL) -> Kept? {
        guard let page = saved?.page(for: url) else { return nil }
        return copy(for: page)
    }

    func file(for copy: OfflineCopy) -> URL {
        folder.appendingPathComponent(copy.fileName)
    }

    // MARK: - asking for the copy

    /// The next load of this saved page shows its copy, whatever the connection.
    func prefer(_ id: UUID) {
        asked.insert(id)
    }

    /// Whether the copy was asked for, said once.
    func took(_ id: UUID) -> Bool {
        asked.remove(id) != nil
    }

    // MARK: - keeping

    /// Written off the main thread. Nil when it couldn't be, or is too big.
    @discardableResult
    func keep(_ data: Data, as kind: OfflineCopy.Kind, for id: UUID) async -> OfflineCopy? {
        guard data.count <= Offline.most else { return nil }
        let file = folder.appendingPathComponent(OfflineCopy.fileName(id: id, kind: kind))
        let written = await onDisk {
            guard Offline.make(file.deletingLastPathComponent()) else { return false }
            return (try? data.write(to: file, options: .atomic)) != nil
        }
        return written ? kept(OfflineCopy(id: id, kind: kind, bytes: data.count)) : nil
    }

    /// A file that's somewhere else, copied in: a PDF from the reader's folder.
    @discardableResult
    func keep(copyOf source: URL, as kind: OfflineCopy.Kind, for id: UUID) async -> OfflineCopy? {
        let file = folder.appendingPathComponent(OfflineCopy.fileName(id: id, kind: kind))
        let bytes = await onDisk { () -> Int? in
            let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= Offline.most, Offline.make(file.deletingLastPathComponent()) else { return nil }
            try? FileManager.default.removeItem(at: file)
            guard (try? FileManager.default.copyItem(at: source, to: file)) != nil else { return nil }
            return size
        }
        return bytes.flatMap { kept(OfflineCopy(id: id, kind: kind, bytes: $0)) }
    }

    /// A copy made for a page that was unsaved meanwhile goes again.
    private func kept(_ copy: OfflineCopy) -> OfflineCopy? {
        if let saved, saved.isLoaded, !saved.saved.pages.contains(where: { $0.id == copy.id }) {
            let file = file(for: copy)
            Offline.disk.async { try? FileManager.default.removeItem(at: file) }
            return nil
        }
        shelf.add(copy)
        return copy
    }

    func began(_ id: UUID) { keeping.insert(id) }
    func ended(_ id: UUID) { keeping.remove(id) }

    /// Asked for by hand: a copy removed before may be made again, and the
    /// tab that makes it says so.
    func want(_ id: UUID) {
        wanted.insert(id)
        guard declined.remove(id) != nil else { return }
        let marker = marker(for: id)
        Offline.disk.async { try? FileManager.default.removeItem(at: marker) }
    }

    /// Whether the copy was asked for by hand, said once.
    func wants(_ id: UUID) -> Bool {
        wanted.remove(id) != nil
    }

    // MARK: - removing

    /// The saved pages went: their copies follow, and nothing is left to
    /// say they ever had one.
    func remove(_ ids: Set<UUID>) {
        var files = ids.flatMap { shelf.remove($0) }.map(file(for:))
        files += ids.intersection(declined).map(marker(for:))
        declined.subtract(ids)
        wanted.subtract(ids)
        guard !files.isEmpty else { return }
        Offline.disk.async { for file in files { try? FileManager.default.removeItem(at: file) } }
    }

    /// The copies alone, by hand: the pages stay saved, and none of them
    /// is copied again until it's asked for.
    func removeCopies(of ids: Set<UUID>) {
        let files = ids.flatMap { shelf.remove($0) }.map(file(for:))
        let markers = ids.map(marker(for:))
        let folder = folder
        declined.formUnion(ids)
        wanted.subtract(ids)
        Offline.disk.async {
            for file in files { try? FileManager.default.removeItem(at: file) }
            guard Offline.make(folder) else { return }
            for marker in markers { FileManager.default.createFile(atPath: marker.path, contents: nil) }
        }
    }

    // MARK: - the folder

    private func marker(for id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString).appendingPathExtension(Offline.off)
    }

    private func onDisk<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { done in
            Offline.disk.async { done.resume(returning: work()) }
        }
    }

    private nonisolated static func read(_ folder: URL) -> (copies: [OfflineCopy], declined: Set<UUID>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        var copies: [OfflineCopy] = []
        var declined: Set<UUID> = []
        for file in files {
            if file.pathExtension == off, let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) {
                declined.insert(id)
            } else if let (id, kind) = OfflineCopy.parse(fileName: file.lastPathComponent) {
                let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                copies.append(OfflineCopy(id: id, kind: kind, bytes: bytes))
            }
        }
        return (copies, declined)
    }

    /// Made on first use, and kept out of the phone's backup.
    private nonisolated static func make(_ folder: URL) -> Bool {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return true }
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return false }
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return true
    }
}
