import Foundation

struct SavedNote: Codable, Equatable {
    var id = UUID()
    var text: String
    var note: String?
    var pageURL: String
    var pageTitle: String?
    var browser: String?
    var createdAt = Date()

    var item: ClipItem? {
        ClipItem.webNote(
            id: id,
            text: text,
            note: note,
            pageURL: pageURL,
            pageTitle: pageTitle,
            browser: browser,
            createdAt: createdAt
        )
    }
}

/// File-backed dropbox for web notes written by browser/AI helpers when Klipboard may be closed.
final class NoteInbox {
    static let defaultFolder: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport.appendingPathComponent("Klipboard/inbox", isDirectory: true)
    }()

    let folder: URL
    private var source: DispatchSourceFileSystemObject?

    init(folder: URL = NoteInbox.defaultFolder) {
        self.folder = folder
    }

    deinit {
        stop()
    }

    func add(_ note: SavedNote) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(note)
        let fileURL = folder.appendingPathComponent("\(note.id.uuidString).json")
        try data.write(to: fileURL, options: .atomic)
    }

    /// Reads waiting notes without moving, renaming, or deleting any file.
    func waiting() -> [SavedNote] {
        readPending(setAsideBroken: false).map(\.note)
    }

    func empty(_ save: ([SavedNote]) -> Void) {
        let pending = readPending(setAsideBroken: true)
        guard !pending.isEmpty else { return }

        save(pending.map(\.note))
        let fm = FileManager.default
        for entry in pending {
            // Remove only after save returns so a crash cannot lose the note.
            try? fm.removeItem(at: entry.url)
        }
    }

    private func readPending(setAsideBroken: Bool) -> [(url: URL, note: SavedNote)] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let decoder = JSONDecoder()
        var pending: [(url: URL, note: SavedNote)] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let note = try? decoder.decode(SavedNote.self, from: data) else {
                if setAsideBroken {
                    setAsideBrokenFile(at: url)
                }
                continue
            }
            pending.append((url, note))
        }

        pending.sort { $0.note.createdAt < $1.note.createdAt }
        return pending
    }

    func watch(_ onChange: @escaping () -> Void) {
        stop()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { onChange() }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func setAsideBrokenFile(at url: URL) {
        let fm = FileManager.default
        let badURL = url.appendingPathExtension("bad")
        try? fm.removeItem(at: badURL)
        try? fm.moveItem(at: url, to: badURL)
    }
}
