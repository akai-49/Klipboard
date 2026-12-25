import CryptoKit
import Foundation

final class ClipItem: Identifiable, Codable, Equatable {
    var id: UUID
    var typeRaw: String
    var createdAt: Date
    var sourceApp: String?
    /// Bundle ID of the app that was frontmost when copied (nil for items saved before v0.2).
    var sourceBundleID: String?
    var isPinned: Bool
    var isFavorite: Bool
    var isPrivate: Bool?
    var customName: String?
    var note: String?
    var pageURL: String?
    var pageTitle: String?

    /// Plain-text form used for search and for text/url/color previews.
    var text: String?
    /// Raw payload for rtf/color, and for images until the store offloads them to disk.
    var data: Data?
    /// Web formatting (public.html) copied along with rich text.
    var html: Data?
    /// Text read from an image; nil until it has been scanned, "" when none was found.
    var imageText: String?
    /// Title made by the on-device model; nil until it has been tried, "" when it had none.
    var autoTitle: String?
    /// Everyday words for what the item is about, used by search.
    var searchWords: [String]?
    /// File name under `imagesFolder` once image bytes are offloaded (keeps RAM and JSON small).
    var imageFile: String?
    /// Byte count of the image payload for cheap comparison without reading disk.
    var imageByteCount: Int?
    /// Hex-encoded SHA-256 hash of the image content for fast O(1) deduplication without disk I/O.
    var contentHash: String?
    var fileURLString: String?
    /// Every file copied together (v0.2+); `fileURLString` holds the first for older versions.
    var fileURLStrings: [String]?
    /// Folder under `filesFolder` holding Klipboard's own copy of the files, if one was kept.
    var savedFilesFolder: String?

    static let imagesFolder: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return appSupport.appendingPathComponent("Klipboard/images", isDirectory: true)
    }()

    static let filesFolder: URL = imagesFolder
        .deletingLastPathComponent()
        .appendingPathComponent("files", isDirectory: true)

    static func sha256Hex(for data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Payload bytes, read from disk for offloaded images.
    func payload(in folder: URL = ClipItem.imagesFolder) -> Data? {
        data ?? imageFile.flatMap { try? Data(contentsOf: folder.appendingPathComponent($0)) }
    }

    var payload: Data? {
        payload(in: ClipItem.imagesFolder)
    }

    func diskFileSize(in folder: URL = ClipItem.imagesFolder) -> Int? {
        guard let imageFile else { return nil }
        let url = folder.appendingPathComponent(imageFile)
        return (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }

    var diskFileSize: Int? {
        diskFileSize(in: ClipItem.imagesFolder)
    }

    init(
        type: ClipboardType,
        text: String? = nil,
        data: Data? = nil,
        html: Data? = nil,
        fileURLString: String? = nil,
        fileURLStrings: [String]? = nil,
        sourceApp: String? = nil,
        sourceBundleID: String? = nil,
        customName: String? = nil,
        note: String? = nil
    ) {
        self.id = UUID()
        self.typeRaw = type.rawValue
        self.createdAt = Date()
        self.sourceApp = sourceApp
        self.sourceBundleID = sourceBundleID
        self.isPinned = false
        self.isFavorite = false
        self.customName = customName
        self.note = note
        self.text = text
        self.data = data
        self.html = html
        if let data {
            self.imageByteCount = data.count
            if type == .image {
                self.contentHash = Self.sha256Hex(for: data)
            }
        }
        self.fileURLString = fileURLStrings?.first ?? fileURLString
        self.fileURLStrings = fileURLStrings
    }

    var type: ClipboardType {
        ClipboardType(rawValue: typeRaw) ?? .text
    }

    var isWebNote: Bool { pageURL != nil }

    static func webNote(
        id: UUID = UUID(),
        text: String,
        note: String?,
        pageURL: String,
        pageTitle: String?,
        browser: String?,
        createdAt: Date = Date()
    ) -> ClipItem? {
        guard let url = URL(string: pageURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              !(url.host ?? "").isEmpty else {
            return nil
        }
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = pageTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawBody = trimmedText.isEmpty ? trimmedTitle : text
        guard !rawBody.isEmpty else { return nil }

        let cleanNote: String?
        if let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            cleanNote = String(note.prefix(Prefs.maxTextLength))
        } else {
            cleanNote = nil
        }

        let item = ClipItem(
            type: .text,
            text: String(rawBody.prefix(Prefs.maxTextLength)),
            sourceApp: browser,
            note: cleanNote
        )
        item.id = id
        item.createdAt = createdAt
        item.pageURL = pageURL
        item.pageTitle = pageTitle
        return item
    }

    var fileURL: URL? {
        fileURLString.flatMap(URL.init(string:))
    }

    /// All copied files, as they were when copied.
    var fileURLs: [URL] {
        (fileURLStrings ?? fileURLString.map { [$0] } ?? []).compactMap(URL.init(string:))
    }

    /// The original files where they still exist, otherwise Klipboard's saved copy.
    func pasteableFileURLs(savedIn base: URL = ClipItem.filesFolder) -> [URL] {
        let fm = FileManager.default
        return fileURLs.enumerated().compactMap { index, url in
            if fm.fileExists(atPath: url.path) { return url }
            guard let savedFilesFolder else { return nil }
            let copy = base
                .appendingPathComponent(savedFilesFolder)
                .appendingPathComponent(String(index))
                .appendingPathComponent(url.lastPathComponent)
            return fm.fileExists(atPath: copy.path) ? copy : nil
        }
    }

    /// One-line preview text shown in the list row.
    var previewText: String {
        switch type {
        case .text, .rtf, .url, .color:
            return text ?? ""
        case .file:
            let names = fileURLs.map(\.lastPathComponent)
            guard let first = names.first else { return text ?? "" }
            return names.count > 1 ? "\(first) + \(names.count - 1) more" : first
        case .image:
            return text ?? "Image"
        }
    }

    /// Title shown in the list row: the user's name, a made title where the text doesn't fit, or the text.
    var displayTitle: String {
        if let customName, !customName.isEmpty { return customName }
        if let shownAutoTitle { return shownAutoTitle }
        return previewText
    }

    /// The made title, only for items whose own text says little in one line.
    var shownAutoTitle: String? {
        guard let autoTitle, !autoTitle.isEmpty else { return nil }
        switch type {
        case .image: return autoTitle
        case .text, .rtf:
            let text = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text.count > 80 || text.contains(where: \.isNewline) ? autoTitle : nil
        case .url, .file, .color: return nil
        }
    }

    /// Everything about the item that search by meaning looks at.
    var searchableText: String {
        ([customName, autoTitle, searchWords?.joined(separator: " "), note, pageTitle, pageURL, sourceApp, previewText, imageText] as [String?])
            .compactMap { $0 }.joined(separator: "\n")
    }

    /// Checks if another item has the exact same clipboard content.
    func hasSameContent(as other: ClipItem) -> Bool {
        guard type == other.type, isWebNote == other.isWebNote else { return false }
        if isWebNote {
            return text == other.text && note == other.note && pageURL == other.pageURL
        }
        switch type {
        case .text, .url, .color:
            return text != nil && text == other.text
        case .rtf:
            if let d1 = data, let d2 = other.data {
                return d1 == d2
            }
            if let h1 = html, let h2 = other.html {
                return h1 == h2
            }
            return text != nil && text == other.text
        case .image:
            // 1. Fast-path: O(1) in-memory content hash comparison (zero disk I/O)
            if let h1 = contentHash, let h2 = other.contentHash {
                return h1 == h2
            }
            // 2. Cheap size comparison (zero disk reads)
            let s1 = imageByteCount ?? data?.count ?? diskFileSize
            let s2 = other.imageByteCount ?? other.data?.count ?? other.diskFileSize
            if let s1, let s2, s1 != s2 {
                return false
            }
            // 3. Fall back to byte comparison only when cheap fields are identical or missing
            guard let p1 = payload, let p2 = other.payload else { return false }
            if contentHash == nil {
                contentHash = Self.sha256Hex(for: p1)
            }
            if other.contentHash == nil {
                other.contentHash = Self.sha256Hex(for: p2)
            }
            return p1 == p2
        case .file:
            let u1 = fileURLs
            let u2 = other.fileURLs
            return !u1.isEmpty && u1 == u2
        }
    }

    static func == (lhs: ClipItem, rhs: ClipItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.isPinned == rhs.isPinned &&
        lhs.isFavorite == rhs.isFavorite &&
        lhs.createdAt == rhs.createdAt &&
        lhs.sourceApp == rhs.sourceApp &&
        lhs.sourceBundleID == rhs.sourceBundleID &&
        lhs.text == rhs.text &&
        lhs.fileURLString == rhs.fileURLString &&
        lhs.customName == rhs.customName &&
        lhs.note == rhs.note &&
        lhs.pageURL == rhs.pageURL &&
        lhs.pageTitle == rhs.pageTitle
    }
}
