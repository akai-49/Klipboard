import Foundation

@MainActor
final class SnippetStore: ObservableObject {
    @Published var snippets: [Snippet] = [] {
        didSet { save() }
    }

    /// nil keeps snippets in memory only (tests).
    private let fileURL: URL?
    /// Snippets that couldn't be read at launch, if any. They were moved here instead of being overwritten.
    private(set) var damagedFile: URL?

    nonisolated static let defaultURL = ClipItem.imagesFolder
        .deletingLastPathComponent()
        .appendingPathComponent("snippets.json")

    init(fileURL: URL? = SnippetStore.defaultURL) {
        self.fileURL = fileURL
        if let fileURL {
            let loaded = SafeJSON.load([Snippet].self, from: fileURL)
            damagedFile = loaded.damagedFile
            snippets = loaded.value ?? []
        }
    }

    @discardableResult
    func add(name: String, text: String) -> Snippet {
        let snippet = Snippet(name: name, text: text)
        snippets.append(snippet)
        return snippet
    }

    func delete(id: Snippet.ID) {
        snippets.removeAll { $0.id == id }
    }

    /// Puts a deleted snippet back where it was, or at the end if the list got shorter.
    func restore(_ snippet: Snippet, at index: Int) {
        snippets.insert(snippet, at: min(index, snippets.count))
    }

    /// Merges imported snippets without creating duplicates for already-existing IDs.
    func importSnippets(_ newSnippets: [Snippet]) {
        let existingIDs = Set(snippets.map(\.id))
        let additions = newSnippets.filter { !existingIDs.contains($0.id) }
        guard !additions.isEmpty else { return }
        snippets.append(contentsOf: additions)
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(snippets) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
