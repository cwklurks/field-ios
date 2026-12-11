// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation

/// A file a page hands over to keep: which responses are one, and what the
/// file is called in the folder it lands in.
public enum FileDownload {
    /// Whether a response is a file to keep rather than a page to show: the
    /// site said so (`Content-Disposition: attachment`), or WebKit has no
    /// way to show its type.
    public static func wanted(canShow: Bool, disposition: String?) -> Bool {
        guard canShow else { return true }
        let type = disposition?.split(separator: ";", omittingEmptySubsequences: false).first ?? ""
        return type.trimmingCharacters(in: .whitespaces).lowercased() == "attachment"
    }

    /// Room for the number a taken name gets, under the 255 bytes a file
    /// name may take.
    public static let longest = 240

    /// What the file is called: the name the site suggested, made safe to be
    /// one file in the folder, and numbered if `taken` says there's one
    /// already ("report 2.pdf"), as Files does.
    public static func name(_ suggested: String, taken: (String) -> Bool) -> String {
        let (stem, ending) = split(clean(suggested))
        let name = stem + ending
        guard taken(name) else { return name }
        var number = 2
        while taken("\(stem) \(number)\(ending)") { number += 1 }
        return "\(stem) \(number)\(ending)"
    }

    /// A name short enough to say in a toast, cut in the middle so its
    /// extension still shows.
    public static func brief(_ name: String, limit: Int = 32) -> String {
        guard name.count > limit, limit > 2 else { return name }
        let head = limit / 2
        let tail = limit - head - 1
        return name.prefix(head) + "…" + name.suffix(tail)
    }

    /// Only what follows the last slash, on one line, not hidden, no colon
    /// (a slash in the Finder), and short enough to be a file name.
    private static func clean(_ suggested: String) -> String {
        let last = suggested.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        var name = String(last.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        guard !name.isEmpty else { return "Download" }
        var (stem, ending) = split(name)
        while (stem + ending).utf8.count > longest, stem.count > 1 { stem.removeLast() }
        return stem + ending
    }

    /// The name and its extension, dot included. `.tar.gz` and its kind are
    /// one extension.
    private static func split(_ name: String) -> (stem: String, ending: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, "") }
        var stem = String(name[..<dot])
        var ending = String(name[dot...])
        if stem.lowercased().hasSuffix(".tar"), stem.count > 4 {
            ending = String(stem.suffix(4)) + ending
            stem.removeLast(4)
        }
        return (stem, ending)
    }
}
