import Foundation
import Vision

/// Reads text in images on this Mac; nothing is sent anywhere.
///
/// Vision keeps about 50 MB of models loaded until the process quits, so saved images are
/// read by a second copy of the app that exits as soon as it has printed the text.
enum ImageTextReader {
    static let helperArgument = "--read-image-text"

    /// Text in the image at `file`, read by a helper process. Throws if the helper can't start.
    static func textUsingHelper(inFile file: URL, helper: URL? = Bundle.main.executableURL) throws -> String {
        guard let helper else { throw CocoaError(.fileNoSuchFile) }
        let output = Pipe()
        let process = Process()
        process.executableURL = helper
        process.arguments = [helperArgument, file.path]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .utility
        try process.run()
        let text = try output.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        // An image that crashes the helper counts as having no text, so it isn't tried forever.
        return process.terminationStatus == 0 ? String(decoding: text, as: UTF8.self) : ""
    }

    /// Prints the text and returns true when this process was started as the helper.
    static func runAsHelper(_ arguments: [String] = CommandLine.arguments) -> Bool {
        guard arguments.count == 3, arguments[1] == helperArgument else { return false }
        let image = try? Data(contentsOf: URL(fileURLWithPath: arguments[2]))
        FileHandle.standardOutput.write(Data((image.map(text) ?? "").utf8))
        return true
    }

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
    private let helper: URL?
    private var task: Task<Void, Never>?
    /// Called after each image, so it can be titled.
    var onRead: (() -> Void)?

    init(store: ClipboardStore, pause: Duration = .milliseconds(500), helper: URL? = Bundle.main.executableURL) {
        self.store = store
        self.helper = helper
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
        let text = await Task.detached(priority: .utility) { [helper] () -> String? in
            // Only images that couldn't be saved to disk are still in memory.
            guard let name = item.imageFile else { return item.data.map(ImageTextReader.text) ?? "" }
            return try? ImageTextReader.textUsingHelper(inFile: folder.appendingPathComponent(name), helper: helper)
        }.value
        // Without a helper the image stays unread and the next scan tries again.
        guard !Task.isCancelled, let text else { return false }
        item.imageText = text
        store.save()
        onRead?()
        return true
    }
}
