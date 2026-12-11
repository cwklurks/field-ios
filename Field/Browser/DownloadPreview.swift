// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import QuickLook
import UIKit

/// A downloaded file, opened: Quick Look shows what it can, and for the
/// rest it has the share sheet, where Save to Files is.
@MainActor final class DownloadPreview: NSObject, QLPreviewControllerDataSource {
    let file: URL
    /// Private's, for a private tab's file: it closes with the wipe.
    private(set) weak var space: PrivateSpace?
    private weak var shown: UIViewController?

    init(file: URL, space: PrivateSpace?) {
        self.file = file
        self.space = space
    }

    /// Over whatever is on top. False when there's nothing to show it over.
    @discardableResult
    func present() -> Bool {
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        guard var top = window?.rootViewController else { return false }
        while let above = top.presentedViewController { top = above }
        // A PDF opens in Field's own reader (Field/PDF), as one on a page does.
        if let reader = PDFSheet.make(file: file, secret: space != nil) {
            top.present(reader, animated: true)
            shown = reader
            return true
        }
        let preview = QLPreviewController()
        preview.dataSource = self
        top.present(preview, animated: true)
        shown = preview
        return true
    }

    func dismiss() {
        shown?.dismiss(animated: false)
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        file as NSURL
    }
}
