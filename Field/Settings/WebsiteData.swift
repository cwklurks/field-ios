// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.

import WebKit

/// What sites keep on the phone for your everyday tabs: cookies, storage,
/// caches. Private has a store of its own, in memory, which this never
/// touches; nor the blocker's compiled lists, which aren't website data.
@MainActor
enum WebsiteData {
    /// Everything sites have kept. Open tabs keep their pages; their next
    /// load goes without cookies, so a site you were signed in to asks again.
    static func clear() async {
        // PDFs read in everyday tabs are a cache like the rest.
        await PDFFiles.clear()
        await WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
        )
    }
}
