import Foundation
import Testing
@testable import FieldKit

/// Which responses are files to keep, and what a kept file is called.
struct FileDownloadTests {
    @Test func anAttachmentIsAFileToKeep() {
        #expect(FileDownload.wanted(canShow: true, disposition: "attachment"))
        #expect(FileDownload.wanted(canShow: true, disposition: "attachment; filename=\"report.pdf\""))
        #expect(FileDownload.wanted(canShow: true, disposition: " Attachment ;filename=a.txt"))
    }

    @Test func aPageToShowIsNot() {
        #expect(!FileDownload.wanted(canShow: true, disposition: nil))
        #expect(!FileDownload.wanted(canShow: true, disposition: ""))
        #expect(!FileDownload.wanted(canShow: true, disposition: "inline; filename=\"report.pdf\""))
        // Only the type itself, not anything that starts like it.
        #expect(!FileDownload.wanted(canShow: true, disposition: "attachments"))
    }

    @Test func whatWebKitCantShowIsAFileToKeep() {
        #expect(FileDownload.wanted(canShow: false, disposition: nil))
        #expect(FileDownload.wanted(canShow: false, disposition: "inline"))
    }

    @Test func aFreeNameIsKept() {
        #expect(FileDownload.name("report.pdf") { _ in false } == "report.pdf")
    }

    /// As Files does: the number goes before the extension.
    @Test func aTakenNameIsNumbered() {
        #expect(FileDownload.name("report.pdf") { $0 == "report.pdf" } == "report 2.pdf")
        #expect(FileDownload.name("report.pdf") { ["report.pdf", "report 2.pdf"].contains($0) } == "report 3.pdf")
        #expect(FileDownload.name("README") { $0 == "README" } == "README 2")
        #expect(FileDownload.name("archive.tar.gz") { $0 == "archive.tar.gz" } == "archive 2.tar.gz")
        #expect(FileDownload.name("v1.2.zip") { $0 == "v1.2.zip" } == "v1.2 2.zip")
    }

    /// A name is one file in the folder: no way out of it, nothing hidden.
    @Test func aNameStaysInItsFolder() {
        #expect(FileDownload.name("../../etc/passwd") { _ in false } == "passwd")
        #expect(FileDownload.name("C:\\Users\\me\\a.txt") { _ in false } == "a.txt")
        #expect(FileDownload.name("12:30 notes.txt") { _ in false } == "12-30 notes.txt")
        #expect(FileDownload.name(".hidden") { _ in false } == "hidden")
        #expect(FileDownload.name("line\nbreak.txt") { _ in false } == "linebreak.txt")
    }

    @Test func noNameIsDownload() {
        #expect(FileDownload.name("") { _ in false } == "Download")
        #expect(FileDownload.name("..") { _ in false } == "Download")
        #expect(FileDownload.name("  /  ") { _ in false } == "Download")
    }

    /// Short of the 255 bytes a file name may take, with its extension kept.
    @Test func aLongNameIsCut() {
        let name = FileDownload.name(String(repeating: "é", count: 300) + ".pdf") { _ in false }
        #expect(name.utf8.count <= FileDownload.longest)
        #expect(name.hasSuffix(".pdf"))
    }

    /// For a toast: both ends of the name, so the extension still shows.
    @Test func aToastSaysAShortName() {
        #expect(FileDownload.brief("report.pdf") == "report.pdf")
        let brief = FileDownload.brief("quarterly-financial-report-for-the-board-final-v7.pdf", limit: 24)
        #expect(brief.count == 24)
        #expect(brief.hasPrefix("quarterly-fi"))
        #expect(brief.hasSuffix("v7.pdf"))
        #expect(brief.contains("…"))
    }
}
