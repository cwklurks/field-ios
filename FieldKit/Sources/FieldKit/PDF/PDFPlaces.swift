// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

/// The page you were on in each PDF, so it opens there again. Kept by the
/// PDF's address, the most recent first, and only so many: the oldest go.
/// A plain value: when to write it to its file is the app's business.
public struct PDFPlaces: Equatable, Sendable {
    public struct Place: Codable, Equatable, Sendable {
        /// The address, as Saved compares addresses.
        public let key: String
        /// The page, counting from 0.
        public var page: Int
        public var at: Date
    }

    public static let limit = 300

    /// Most recently read first.
    public private(set) var places: [Place] = []

    public init() {}

    /// The page to open on, counting from 0; nil for a PDF not read before.
    public func page(for url: URL) -> Int? {
        let key = Saved.key(url)
        return places.first { $0.key == key }?.page
    }

    /// The first page is where any PDF opens, so there's nothing to keep.
    public mutating func remember(_ url: URL, page: Int, now: Date = .now) {
        let key = Saved.key(url)
        places.removeAll { $0.key == key }
        guard page > 0 else { return }
        places.insert(Place(key: key, page: page, at: now), at: 0)
        if places.count > PDFPlaces.limit { places.removeLast(places.count - PDFPlaces.limit) }
    }

    /// Clear History: the places kept since then go, or all of them.
    public mutating func forget(since: Date? = nil) {
        guard let since else { return places = [] }
        places.removeAll { $0.at >= since }
    }

    // MARK: - the file

    /// No file, or one that isn't one, is nothing remembered: a lost place
    /// is the first page, not something to set aside.
    public static func load(from file: URL) -> PDFPlaces {
        var read = PDFPlaces()
        guard let data = try? Data(contentsOf: file),
              let places = try? JSONDecoder().decode([Place].self, from: data) else { return read }
        read.places = Array(places.prefix(limit))
        return read
    }

    public func save(to file: URL) throws {
        let data = try JSONEncoder().encode(places)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: file, options: .atomic)
    }
}
