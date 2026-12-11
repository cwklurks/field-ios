// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
import FieldKit
import UIKit

/// The page you were on in each PDF (FieldKit's PDFPlaces), read once off
/// the main thread and written a moment after a change, and at once when
/// the app goes to the background. A private tab has one of its own with
/// no file: its places live as long as the tab does.
@MainActor final class PDFPlaceStore {
    /// The tests put one of their own here.
    static var shared = PDFPlaceStore(
        file: URL.applicationSupportDirectory.appending(path: "Field/pdf-places.json")
    )

    private let file: URL?
    private var places: PDFPlaces?
    private var reading: Task<PDFPlaces, Never>?
    private var pending: Task<Void, Never>?
    private var leaving: (any NSObjectProtocol)?

    /// With no file, nothing is read or written.
    init(file: URL?) {
        self.file = file
        guard file != nil else { return }
        leaving = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.write() }
        }
    }

    /// Counting from 0; nil for a PDF not read before.
    func page(for url: URL) async -> Int? {
        await loaded().page(for: url)
    }

    func remember(_ url: URL, page: Int) {
        // Read already, whenever a PDF is open: its page was asked for first.
        guard var places else {
            Task {
                _ = await loaded()
                remember(url, page: page)
            }
            return
        }
        guard places.page(for: url) != (page > 0 ? page : nil) else { return }
        places.remember(url, page: page)
        self.places = places
        schedule()
    }

    /// Clear History: the places go with it.
    func forget() {
        Task {
            _ = await loaded()
            places = PDFPlaces()
            write()
        }
    }

    private func loaded() async -> PDFPlaces {
        if let places { return places }
        guard let file else {
            places = PDFPlaces()
            return places!
        }
        if reading == nil {
            reading = Task.detached(priority: .userInitiated) { PDFPlaces.load(from: file) }
        }
        let read = await reading!.value
        if places == nil { places = read }
        return places!
    }

    private func schedule() {
        guard file != nil, pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self, let file = self.file, let places = self.places else { return }
            self.pending = nil
            await Task.detached(priority: .utility) { try? places.save(to: file) }.value
        }
    }

    /// Where it stands, for the moments nothing is moving: the app going
    /// to the background, and a clear from Settings.
    private func write() {
        pending?.cancel()
        pending = nil
        guard let file, let places else { return }
        try? places.save(to: file)
    }
}
