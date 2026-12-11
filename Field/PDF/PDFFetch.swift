// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import Foundation
import WebKit

/// A PDF on its way to the reader's folder, through WebKit's own download:
/// the request the page made, with the page's cookies, and nothing asked
/// twice. It lands beside its place first and moves in whole.
@MainActor final class PDFFetch: NSObject, WKDownloadDelegate {
    let url: URL
    private let file: URL
    private var part: URL { file.appendingPathExtension("part") }
    private var download: WKDownload?
    private var watching: NSKeyValueObservation?
    private var over = false

    /// How much has arrived, 0 to 1, when the site said how much there is.
    var progressed: (Double) -> Void = { _ in }
    /// The file, here; or why not. A small file can be here before anyone
    /// is listening, so how it ended is kept too.
    var finished: (Result<URL, Error>) -> Void = { _ in }
    private(set) var result: Result<URL, Error>?

    init(url: URL, file: URL) {
        self.url = url
        self.file = file
    }

    func begin(_ download: WKDownload) {
        self.download = download
        download.delegate = self
        watching = download.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in self?.progressed(fraction) }
        }
    }

    /// Stopped on purpose: nothing is said, and nothing is left.
    func cancel() {
        guard !over else { return }
        end()
        let part = part
        download?.cancel { _ in try? FileManager.default.removeItem(at: part) }
    }

    private func end() {
        over = true
        watching?.invalidate()
        watching = nil
    }

    // MARK: - WKDownloadDelegate

    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping @MainActor (URL?) -> Void
    ) {
        guard !over else { return completionHandler(nil) }
        // WebKit won't write over a file: one left by a fetch that never ended.
        try? FileManager.default.removeItem(at: part)
        completionHandler(part)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard !over else { return }
        end()
        do {
            try? FileManager.default.removeItem(at: file)
            try FileManager.default.moveItem(at: part, to: file)
            result = .success(file)
        } catch {
            result = .failure(error)
        }
        result.map(finished)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard !over else { return }
        end()
        try? FileManager.default.removeItem(at: part)
        result = .failure(error)
        finished(.failure(error))
    }
}
