// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import CryptoKit
import Foundation
import Testing
@testable import Field

/// Quiet's lists, held to what BlockingSourcesTests asks of the blocker's:
/// each file is in Quiet.bundle with the manifest's hash, under the licence
/// its source states, made from sources that are recorded.
struct QuietListTests {
    private struct Manifest: Decodable {
        struct List: Decodable {
            let name: String
            let file: String
            let licence: String
            let sources: [String]
            let sha256: String
        }

        struct Source: Decodable {
            let name: String
            let licence: String
        }

        let sources: [Source]
        let lists: [List]
        let quiet: [List]
    }

    private func bundled() throws -> (Manifest, URL) {
        let directory = try #require(BlockingManifest.bundled()?.directory)
        let data = try Data(contentsOf: directory.appendingPathComponent("\(BlockingManifest.resource).json"))
        return (try JSONDecoder().decode(Manifest.self, from: data), directory)
    }

    @Test func theCookieListIsQuietsAndOnlyQuiets() throws {
        let (manifest, _) = try bundled()
        #expect(manifest.quiet.map(\.name) == ["easylist-cookie"])
        #expect(!manifest.lists.map(\.name).contains("easylist-cookie"))
        let read = try #require(BlockingManifest.bundled())
        #expect(read.quiet.allSatisfy { $0.isQuiet })
        #expect(!read.lists.contains { $0.isQuiet })
        #expect(read.identifiers.count == read.lists.count + read.quiet.count)
    }

    @Test func everyQuietFileIsShippedWithItsHash() throws {
        let (manifest, directory) = try bundled()
        let shipped = try FileManager.default.contentsOfDirectory(
            atPath: directory.appendingPathComponent("Quiet.bundle").path
        ).filter { $0.hasSuffix(".json.gz") }
        #expect(Set(shipped.map { "Quiet.bundle/\($0)" }) == Set(manifest.quiet.map(\.file)))
        for list in manifest.quiet {
            let json = try Gzip.inflate(Data(contentsOf: directory.appendingPathComponent(list.file)))
            let sha = SHA256.hash(data: json).map { String(format: "%02x", $0) }.joined()
            #expect(sha == list.sha256, "\(list.file) isn't what the manifest says")
        }
    }

    /// The list's own header says CC BY 3.0, and that's what it ships under:
    /// the licence its source records, and one About shows in full.
    @Test func everyQuietListHasItsSourcesLicence() throws {
        let (manifest, _) = try bundled()
        let sources = Dictionary(uniqueKeysWithValues: manifest.sources.map { ($0.name, $0.licence) })
        for list in manifest.quiet {
            #expect(!list.sources.isEmpty)
            for source in list.sources {
                #expect(sources[source] == list.licence, "\(list.name): \(list.licence), source \(source)")
            }
            #expect(Licence.allCases.contains { $0.resource.name == list.licence }, "About doesn't show \(list.licence)")
        }
    }
}
