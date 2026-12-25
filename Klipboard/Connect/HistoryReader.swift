import Foundation

/// Reads saved clipboard history without moving or modifying damaged files.
struct HistoryReader {
    static let defaultFolder: URL = ClipItem.imagesFolder.deletingLastPathComponent()

    private let fileURL: URL

    init(folder: URL = HistoryReader.defaultFolder) {
        self.fileURL = folder.appendingPathComponent("history.json")
    }

    func items() -> [ClipItem] {
        // Helpers never use SafeJSON.load so damaged history is left untouched.
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ClipItem].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.createdAt > $1.createdAt }
    }
}
