import Foundation

/// Reads saved clipboard history without moving or modifying damaged files.
struct HistoryReader {
    static let defaultFolder: URL = ClipItem.imagesFolder.deletingLastPathComponent()

    private let fileURL: URL
    private let inbox: NoteInbox

    init(folder: URL = HistoryReader.defaultFolder) {
        self.fileURL = folder.appendingPathComponent("history.json")
        self.inbox = NoteInbox(folder: folder.appendingPathComponent("inbox", isDirectory: true))
    }

    func items() -> [ClipItem] {
        // Inbox first: the app moves notes from there to history, so this order can't miss one.
        let waiting = inbox.waiting()

        // Helpers never use SafeJSON.load so damaged history is left untouched.
        let historyItems: [ClipItem]
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([ClipItem].self, from: data) {
            historyItems = decoded
        } else {
            historyItems = []
        }

        let knownIDs = Set(historyItems.map(\.id))
        let waitingItems = waiting.compactMap { saved -> ClipItem? in
            guard !knownIDs.contains(saved.id) else { return nil }
            return saved.item
        }

        return (historyItems + waitingItems).sorted { $0.createdAt > $1.createdAt }
    }

    static func normalizedWebURL(_ raw: String?) -> String? {
        guard let raw,
              var components = URLComponents(string: raw),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              !(components.host ?? "").isEmpty else {
            return nil
        }
        components.fragment = nil
        return components.string
    }

    func notes(onPage url: String) -> [ClipItem]? {
        guard let targetURL = Self.normalizedWebURL(url) else { return nil }
        return items().filter { $0.isWebNote && Self.normalizedWebURL($0.pageURL) == targetURL }
    }
}
