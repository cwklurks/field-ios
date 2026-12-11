// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import UIKit
import WebKit

/// Files a page hands over to keep. An everyday tab's land in the app's
/// Downloads folder, which Files shows under On My iPhone; a private tab's
/// land in Private's folder in tmp and go with its wipe.
///
/// It speaks through the tab that asked: a toast when a file starts, with a
/// way to stop it, and one when it's here, with a way to open it.
@MainActor final class Downloads: NSObject, WKDownloadDelegate {
    static let shared = Downloads()

    /// Where everyday files land. The tests point it somewhere of their own.
    var folder = URL.documentsDirectory.appendingPathComponent("Downloads", isDirectory: true)

    /// A file on its way.
    private struct Job {
        let download: WKDownload
        weak var tab: Tab?
        /// From a private tab. Its space is kept apart, since `secret` has
        /// to outlive it.
        let secret: Bool
        weak var space: PrivateSpace?
        /// Private's folder, for a private tab's file.
        let folder: URL?
        /// The tab's toasts, kept so a closed tab's file still says it's here.
        let announce: (String) -> Void
        let offer: (String, Toaster.Offer) -> Void
        var file: URL?
    }

    private var jobs: [ObjectIdentifier: Job] = [:]
    /// Tabs whose page is becoming a download (see turning).
    private var turned: Set<UUID> = []
    /// The file that's open, kept while Quick Look shows it.
    private var preview: DownloadPreview?

    /// The tab's own page is to be a download, not shown.
    func turning(_ tab: Tab) {
        turned.insert(tab.id)
    }

    /// Whether the tab's page has just become a download, which WebKit
    /// reports as a failed load. Asked once for each.
    func took(_ tab: Tab) -> Bool {
        turned.remove(tab.id) != nil
    }

    /// A load that became a download.
    func begin(_ download: WKDownload, from tab: Tab) {
        download.delegate = self
        jobs[ObjectIdentifier(download)] = Job(
            download: download, tab: tab, secret: tab.space != nil, space: tab.space,
            folder: tab.space?.files?.downloads, announce: tab.announce, offer: tab.offer
        )
    }

    /// A private session is being wiped: its files stop arriving, and the
    /// one that's open closes. Their folder goes in the wipe's last step.
    func forget(_ space: PrivateSpace) {
        for (key, job) in jobs where job.space === space {
            jobs[key] = nil
            job.download.cancel(nil)
        }
        guard preview?.space === space else { return }
        preview?.dismiss()
        preview = nil
    }

    // MARK: - WKDownloadDelegate

    /// The suggested name, in the tab's folder, numbered past any file
    /// that's there or on its way.
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping @MainActor (URL?) -> Void
    ) {
        let key = ObjectIdentifier(download)
        guard var job = jobs[key] else { return completionHandler(nil) }
        // A private file never falls back to the everyday folder.
        guard let folder = job.secret ? job.folder : self.folder,
              (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil
        else {
            jobs[key] = nil
            fail(job, named: suggestedFilename)
            return completionHandler(nil)
        }
        let coming = Set(jobs.values.compactMap(\.file?.path))
        let name = FileDownload.name(suggestedFilename) {
            let path = folder.appendingPathComponent($0).path
            return coming.contains(path) || FileManager.default.fileExists(atPath: path)
        }
        let file = folder.appendingPathComponent(name)
        job.file = file
        jobs[key] = job
        say(job, "Downloading \(FileDownload.brief(name))…", Toaster.Offer(title: "Cancel") { [weak self] in
            self?.cancel(download)
        })
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let job = jobs.removeValue(forKey: ObjectIdentifier(download)), let file = job.file else { return }
        let offer = Toaster.Offer(title: "Open") { [weak self] in self?.open(file, for: job) }
        say(job, "Downloaded \(FileDownload.brief(file.lastPathComponent)).", offer, unseen: "A private download finished.")
    }

    /// Nothing is kept to pick it up from later, so what arrived goes.
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        // Not there: stopped on purpose, which isn't a failure.
        guard let job = jobs.removeValue(forKey: ObjectIdentifier(download)) else { return }
        if let file = job.file { try? FileManager.default.removeItem(at: file) }
        fail(job, named: job.file?.lastPathComponent)
    }

    // MARK: -

    private func cancel(_ download: WKDownload) {
        guard let job = jobs.removeValue(forKey: ObjectIdentifier(download)) else { return }
        download.cancel { _ in
            if let file = job.file { try? FileManager.default.removeItem(at: file) }
        }
    }

    private func open(_ file: URL, for job: Job) {
        guard FileManager.default.fileExists(atPath: file.path) else {
            return job.announce("That file isn't there any more.")
        }
        let preview = DownloadPreview(file: file, space: job.space)
        if preview.present() { self.preview = preview }
    }

    private func fail(_ job: Job, named name: String?) {
        let text = name.map { "Couldn't download \(FileDownload.brief($0))." } ?? "Couldn't download that file."
        say(job, text, unseen: "A private download didn't finish.")
    }

    /// A private file is named, and offered, only over its own page. With
    /// Private off to the side, or its tab asleep or closed, it's `unseen`
    /// instead, or nothing: the toast is the one the everyday tabs use, and
    /// its Open would get past Private's lock.
    private func say(_ job: Job, _ text: String, _ offer: Toaster.Offer? = nil, unseen: String? = nil) {
        guard !job.secret || job.tab?.onScreen == true else {
            if let unseen { job.announce(unseen) }
            return
        }
        if let offer { job.offer(text, offer) } else { job.announce(text) }
    }
}
