// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import CryptoKit
import Foundation
import PDFKit

/// Where a PDF being read is kept: for an everyday tab the app's caches,
/// which iOS may empty and Field trims itself; for a private tab Private's
/// own folder in tmp, which goes with its wipe. Named by the address's
/// hash, so a tab that comes back to a PDF finds it without asking the site.
@MainActor enum PDFFiles {
    /// The tests point it somewhere of their own.
    static var folder = URL.cachesDirectory.appending(path: "Field/PDF", directoryHint: .isDirectory)

    /// How much the everyday folder may hold before the oldest go.
    static let room = 300_000_000

    /// The file a PDF at `url` is kept in, there or not. Nil when there's
    /// nowhere to keep it: a private tab's never falls back to the caches.
    static func file(for url: URL, secret: Bool, in space: PrivateSpace?) -> URL? {
        let base = secret ? space?.files?.downloads?.appendingPathComponent(".reading", isDirectory: true) : folder
        guard let base else { return nil }
        let attributes: [FileAttributeKey: Any]? = secret ? [.protectionKey: FileProtectionType.complete] : nil
        guard (try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: attributes)) != nil else {
            return nil
        }
        return base.appendingPathComponent(name(for: url))
    }

    nonisolated static func name(for url: URL) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined() + ".pdf"
    }

    /// Read now: the last to go when the folder is trimmed.
    nonisolated static func touch(_ file: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
    }

    /// The least recently read go until what's left fits. Off the main thread.
    static func trim() {
        let (folder, room) = (folder, room)
        Task.detached(priority: .utility) {
            let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
            var kept = files.compactMap { file -> (URL, Date, Int)? in
                guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
                return (file, values.contentModificationDate ?? .distantPast, values.fileSize ?? 0)
            }.sorted { $0.1 > $1.1 }
            var total = kept.reduce(0) { $0 + $1.2 }
            while total > room, let oldest = kept.popLast() {
                try? FileManager.default.removeItem(at: oldest.0)
                total -= oldest.2
            }
        }
    }

    /// Clear Cookies and Website Data: what was read is a cache like any other.
    static func clear() async {
        let folder = folder
        await Task.detached { try? FileManager.default.removeItem(at: folder) }.value
    }

    /// The document in a file, read off the main thread. Nil for a file
    /// that isn't a PDF, or has no pages.
    static func open(_ file: URL) async -> PDFDocument? {
        await Task.detached(priority: .userInitiated) {
            guard let document = PDFDocument(url: file), document.pageCount > 0 || document.isLocked else { return nil as Carried? }
            return Carried(document: document)
        }.value?.document
    }

    /// A document on its way to the main thread, where alone it's used.
    private nonisolated struct Carried: @unchecked Sendable {
        let document: PDFDocument
    }
}
