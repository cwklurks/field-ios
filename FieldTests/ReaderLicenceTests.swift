import CryptoKit
import Foundation
import Testing
@testable import Field

/// Readability ships as Mozilla published it, under the Apache License, and
/// About and NOTICE say so.
struct ReaderLicenceTests {
    @Test(arguments: ["Readability", "Readability-readerable"])
    func eachFileIsBundledWithItsLicenceHeader(_ name: String) throws {
        let url = try #require(Bundle.main.url(forResource: name, withExtension: "js"), "\(name).js isn't in the app")
        let source = try String(contentsOf: url, encoding: .utf8)
        #expect(source.contains("Licensed under the Apache License, Version 2.0"))
    }

    /// NOTICE records each file's sha256; the app carries exactly those files.
    @Test(arguments: ["Readability", "Readability-readerable"])
    func theBundledFilesAreTheOnesNoticeNames(_ name: String) throws {
        let file = try Data(contentsOf: try #require(Bundle.main.url(forResource: name, withExtension: "js")))
        let digest = SHA256.hash(data: file).map { String(format: "%02x", $0) }.joined()
        let notice = try String(contentsOf: try #require(Bundle.main.url(forResource: "NOTICE", withExtension: "md")), encoding: .utf8)
        #expect(notice.contains(digest), "NOTICE doesn't name \(name).js's sha256 \(digest)")
    }

    @Test func noticeNamesTheVersionAndLicence() throws {
        let notice = try String(contentsOf: try #require(Bundle.main.url(forResource: "NOTICE", withExtension: "md")), encoding: .utf8)
        #expect(notice.contains("**Readability** \(ReaderScripts.readabilityVersion)"))
        #expect(notice.contains("Apache License 2.0"))
    }

    @Test func aboutListsItUnderTheApacheLicence() {
        #expect(Licence.apache.covers.contains("Readability"))
    }
}
