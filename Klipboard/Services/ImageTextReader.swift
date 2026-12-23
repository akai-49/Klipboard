import Foundation
import Vision

/// Reads text in images on this Mac; nothing is sent anywhere.
enum ImageTextReader {
    /// Recognized lines, or "" when there is no text or the image can't be read.
    static func text(in image: Data) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try? VNImageRequestHandler(data: image).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return String(lines.joined(separator: "\n").prefix(Prefs.maxTextLength))
    }
}

/// Fills in `imageText` for images in history, newest first and one at a time.
@MainActor
final class ImageTextScanner {
    private let store: ClipboardStore
    /// Rest between images, so a long history doesn't keep the CPU busy.
    private let pause: Duration
    private var task: Task<Void, Never>?

    init(store: ClipboardStore, pause: Duration = .milliseconds(500)) {
        self.store = store
        self.pause = pause
    }

    /// Starts reading unless a scan is already running; that one picks up new images too.
    @discardableResult
    func scan() -> Task<Void, Never>? {
        guard task == nil, nextItem != nil else { return task }
        task = Task { [weak self, pause] in
            while !Task.isCancelled, await self?.readNext() == true {
                try? await Task.sleep(for: pause)
            }
            // A cancelled scan may already have been replaced by a new one.
            if !Task.isCancelled { self?.task = nil }
        }
        return task
    }

    /// Stops reading and removes the text found so far.
    func forget() {
        task?.cancel()
        task = nil
        let read = store.fetchAll().filter { $0.imageText != nil }
        guard !read.isEmpty else { return }
        read.forEach { $0.imageText = nil }
        store.save()
    }

    private var nextItem: ClipItem? {
        store.fetchAll().first { $0.type == .image && $0.imageText == nil }
    }

    private func readNext() async -> Bool {
        guard let item = nextItem else { return false }
        let folder = store.currentImagesFolder
        let text = await Task.detached(priority: .utility) {
            item.payload(in: folder).map(ImageTextReader.text) ?? ""
        }.value
        guard !Task.isCancelled else { return false }
        item.imageText = text
        store.save()
        return true
    }
}
