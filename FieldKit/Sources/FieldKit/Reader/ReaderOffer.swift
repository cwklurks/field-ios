// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import Foundation

/// Which finished pages Reader asks Readability about.
public enum ReaderOffer {
    /// A web page below a site's front page. A front page is a list of
    /// articles, which Readability's quick check can take for one.
    public static func worthChecking(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        let path = url.path(percentEncoded: false)
        let front: Set<String> = ["", "/", "/index.html", "/index.htm", "/index.php", "/home"]
        return !front.contains(path.lowercased()) || url.query()?.isEmpty == false
    }
}
