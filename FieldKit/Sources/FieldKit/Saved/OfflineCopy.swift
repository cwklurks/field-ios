// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

/// A saved page's copy on the phone, to read with no connection: the page
/// as WebKit archives it, a PDF's own file, or Reader's clean copy. Each is
/// a file named for the saved page it belongs to, so the folder is its own
/// list and nothing else has to agree with it.
public struct OfflineCopy: Equatable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        /// The page whole, as a web archive.
        case page = "webarchive"
        /// A PDF's file.
        case pdf
        /// Reader's clean copy of an article, as a page of its own.
        case clean = "html"
    }

    /// The saved page's.
    public let id: UUID
    public let kind: Kind
    public let bytes: Int

    public init(id: UUID, kind: Kind, bytes: Int) {
        self.id = id
        self.kind = kind
        self.bytes = bytes
    }

    public var fileName: String { OfflineCopy.fileName(id: id, kind: kind) }

    public static func fileName(id: UUID, kind: Kind) -> String {
        "\(id.uuidString).\(kind.rawValue)"
    }

    /// Whose copy a file in the folder is, and of what kind; nil for a file
    /// that isn't one (one half written, or anything else).
    public static func parse(fileName: String) -> (id: UUID, kind: Kind)? {
        let parts = fileName.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let id = UUID(uuidString: String(parts[0])),
              let kind = Kind(rawValue: String(parts[1])) else { return nil }
        return (id, kind)
    }

    /// A size as Files says it: "340 KB", "1.2 MB", "48 MB".
    public static func size(_ bytes: Int) -> String {
        let kb = Double(max(bytes, 0)) / 1000
        if kb < 999.5 { return "\(max(1, Int(kb.rounded()))) KB" }
        let mb = kb / 1000
        if mb < 9.95 { return String(format: "%.1f MB", mb) }
        if mb < 999.5 { return "\(Int(mb.rounded())) MB" }
        return String(format: "%.1f GB", mb / 1000)
    }
}

/// Every copy kept, by the saved page it's for.
public struct OfflineShelf: Equatable, Sendable {
    public private(set) var copies: [UUID: [OfflineCopy]] = [:]

    public init() {}

    public init(_ list: [OfflineCopy]) {
        for copy in list { add(copy) }
    }

    /// The copy to open for a saved page: a PDF's file, else the page
    /// whole, else Reader's.
    public func copy(for id: UUID) -> OfflineCopy? {
        let kept = copies[id] ?? []
        return [.pdf, .page, .clean].lazy.compactMap { kind in kept.first { $0.kind == kind } }.first
    }

    public func has(_ id: UUID) -> Bool { copies[id]?.isEmpty == false }

    /// What a saved page's copies take, together.
    public func bytes(for id: UUID) -> Int {
        (copies[id] ?? []).reduce(0) { $0 + $1.bytes }
    }

    /// How many saved pages have a copy.
    public var count: Int { copies.count }

    public var bytes: Int {
        copies.values.reduce(0) { $0 + $1.reduce(0) { $0 + $1.bytes } }
    }

    /// One of a kind for each page: a new one takes the old one's place.
    public mutating func add(_ copy: OfflineCopy) {
        var kept = (copies[copy.id] ?? []).filter { $0.kind != copy.kind }
        kept.append(copy)
        copies[copy.id] = kept
    }

    /// The copies that went, for their files to follow.
    @discardableResult
    public mutating func remove(_ id: UUID) -> [OfflineCopy] {
        copies.removeValue(forKey: id) ?? []
    }

    /// Copies whose saved page is gone.
    public func orphans(keeping ids: Set<UUID>) -> [OfflineCopy] {
        copies.filter { !ids.contains($0.key) }.flatMap(\.value)
    }
}
