import AppKit
import Combine

/// Type filter chips shown under the search field.
enum ClipFilter: String, CaseIterable, Identifiable {
    case all, text, links, images, files, colors, notes, snippets

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    func matches(_ item: ClipItem) -> Bool {
        switch self {
        case .all: return true
        case .text: return item.type == .text || item.type == .rtf
        case .links: return item.type == .url
        case .images: return item.type == .image
        case .files: return item.type == .file
        case .colors: return item.type == .color
        case .notes: return item.isWebNote
        case .snippets: return false
        }
    }
}

/// One row in the panel: a history item or a snippet.
enum PanelEntry: Identifiable {
    case clip(ClipItem)
    case snippet(Snippet)

    var id: UUID {
        switch self {
        case .clip(let item): return item.id
        case .snippet(let snippet): return snippet.id
        }
    }

    /// Text the AI and translation menus work on.
    var text: String? {
        let text: String?
        switch self {
        case .clip(let item):
            switch item.type {
            case .text, .rtf, .url: text = item.text
            case .image: text = item.imageText
            case .file, .color: text = nil
            }
        case .snippet(let snippet): text = snippet.text
        }
        return text?.isEmpty == false ? text : nil
    }

    var title: String {
        switch self {
        case .clip(let item): return item.displayTitle
        case .snippet(let snippet): return snippet.name
        }
    }
}

@MainActor
final class ClipboardViewModel: ObservableObject {
    @Published var items: [ClipItem] = [] {
        didSet { updateEntries() }
    }
    @Published var searchText: String = "" {
        didSet { updateEntries() }
    }
    @Published var filter: ClipFilter = .all {
        didSet { updateEntries() }
    }
    @Published private(set) var entries: [PanelEntry] = []
    @Published var selectedIndex: Int = 0
    @Published private(set) var pasteStack = PasteStack()

    /// Re-activates the app that was frontmost before the panel opened and returns it.
    var onRestoreFocus: (() -> NSRunningApplication?)?
    /// Called when paste is attempted but Accessibility is not granted.
    var onAccessibilityNeeded: (() -> Void)?

    let snippets: SnippetStore
    let ai: AIActions
    /// Whether the shown items are related to the search instead of containing it.
    @Published private(set) var showsRelated = false
    @Published private(set) var isFindingRelated = false
    private var related: (search: String, ids: [UUID])?
    private var relatedTask: (search: String, task: Task<Void, Never>)?
    private let labeler: ItemLabeler
    private let store: ClipboardStore
    private let monitor = PasteboardMonitor()
    private let screenshots = ScreenshotWatcher()
    private let imageText: ImageTextScanner
    /// The last delete, until it is undone or made final.
    private var pendingDelete: (id: UUID, undo: () -> Void, finish: () -> Void)?
    private var cancellables = Set<AnyCancellable>()
    private var retentionTimer: Timer?

    private static var isRunningTests: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil ||
               ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil ||
               ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        return false
        #endif
    }

    init(store: ClipboardStore, snippets: SnippetStore, startMonitoring: Bool? = nil, textModel: TextModel = .onDevice) {
        self.store = store
        self.snippets = snippets
        imageText = ImageTextScanner(store: store)
        ai = AIActions(model: textModel)
        labeler = ItemLabeler(store: store, model: textModel)
        snippets.$snippets
            .sink { [weak self] list in self?.updateEntries(snippets: list) }
            .store(in: &cancellables)
        applyRetention()
        items = store.fetchAll()
        labeler.onChange = { [weak self, store] in self?.items = store.fetchAll() }
        imageText.onRead = { [weak self] in self?.applyAutoTitleSetting() }
        let shouldMonitor = startMonitoring ?? !Self.isRunningTests
        if shouldMonitor {
            monitor.onNewItem = { [weak self] item in
                self?.capture(item)
            }
            monitor.start()
            screenshots.onScreenshot = { [weak self] url in
                guard !Prefs.isPaused, let item = PasteboardMonitor.imageItem(fromFile: url) else { return }
                self?.capture(item)
            }
            applyScreenshotSetting()
            applyImageTextSetting()
            applyAutoTitleSetting()
            retentionTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.applyRetention() }
            }
        }
    }

    var selectedEntry: PanelEntry? { entries[safe: selectedIndex] }

    private func updateEntries(snippets list: [Snippet]? = nil) {
        let list = list ?? snippets.snippets
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var clips = items.filter(filter.matches)
        let candidates = clips
        if !query.isEmpty {
            clips = clips.filter {
                $0.previewText.lowercased().contains(query) ||
                ($0.customName?.lowercased().contains(query) ?? false) ||
                ($0.note?.lowercased().contains(query) ?? false) ||
                ($0.pageTitle?.lowercased().contains(query) ?? false) ||
                ($0.pageURL?.lowercased().contains(query) ?? false) ||
                ($0.imageText?.lowercased().contains(query) ?? false) ||
                ($0.shownAutoTitle?.lowercased().contains(query) ?? false) ||
                ($0.sourceApp?.lowercased().contains(query) ?? false)
            }
        }
        // Snippets show in their own tab, and at the top of search results under "All".
        let matchingSnippets: [Snippet]
        switch filter {
        case .snippets: matchingSnippets = query.isEmpty ? list : list.filter { $0.matches(query) }
        case .all where !query.isEmpty: matchingSnippets = list.filter { $0.matches(query) }
        default: matchingSnippets = []
        }
        if clips.isEmpty, matchingSnippets.isEmpty, query.count >= 3 {
            clips = relatedClips(to: query, in: candidates)
        } else {
            stopFindingRelated()
        }
        entries = matchingSnippets.map(PanelEntry.snippet) + clips.map(PanelEntry.clip)
        clampSelection()
    }

    // MARK: Search by meaning

    /// Clips found for this search, or none while they are being looked for.
    private func relatedClips(to query: String, in candidates: [ClipItem]) -> [ClipItem] {
        let search = "\(filter.rawValue) \(query)"
        if let related, related.search == search {
            let byID = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let clips = related.ids.compactMap { byID[$0] }
            showsRelated = !clips.isEmpty
            return clips
        }
        showsRelated = false
        if relatedTask?.search != search, !candidates.isEmpty { findRelated(query, search: search, in: candidates) }
        return []
    }

    private func findRelated(_ query: String, search: String, in candidates: [ClipItem]) {
        relatedTask?.task.cancel()
        isFindingRelated = true
        let documents = candidates.prefix(MeaningSearch.limit).map {
            MeaningSearch.Document(id: $0.id, createdAt: $0.createdAt, text: $0.searchableText)
        }
        let model = ai.model
        relatedTask = (search, Task { [weak self] in
            // Wait for a pause in typing.
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let ids = await Task.detached { await MeaningSearch.find(query, in: documents, model: model) }.value
            guard !Task.isCancelled, let self else { return }
            self.related = (search, ids)
            self.relatedTask = nil
            self.isFindingRelated = false
            self.updateEntries()
        })
    }

    private func stopFindingRelated() {
        relatedTask?.task.cancel()
        relatedTask = nil
        related = nil
        if isFindingRelated { isFindingRelated = false }
        if showsRelated { showsRelated = false }
    }

    /// For tests: waits until the current search by meaning is done.
    func waitForRelated() async { await relatedTask?.task.value }

    /// Re-reads settings that affect history (limit, auto-delete, check interval).
    func applySettings() {
        store.maxHistory = Prefs.historyLimit
        store.trim()
        applyRetention()
        monitor.applyInterval()
        applyScreenshotSetting()
        applyImageTextSetting()
        applyAutoTitleSetting()
        items = store.fetchAll()
    }

    private func applyScreenshotSetting() {
        if !Self.isRunningTests, Prefs.saveScreenshots { screenshots.start() } else { screenshots.stop() }
    }

    private func applyImageTextSetting() {
        guard !Self.isRunningTests else { return }
        if Prefs.searchImageText { imageText.scan() } else { imageText.forget() }
    }

    private func applyAutoTitleSetting() {
        guard !Self.isRunningTests else { return }
        if Prefs.autoTitles { labeler.scan() } else { labeler.forget() }
    }

    private func applyRetention() {
        let days = Prefs.retentionDays
        guard days > 0 else { return }
        store.removeItems(olderThan: Date().addingTimeInterval(-Double(days) * 86_400))
        items = store.fetchAll()
    }

    func capture(_ item: ClipItem) {
        // Every copy counts for the stack, even one matching the newest history item.
        pasteStack.push(item)
        if let top = store.fetchAll().first, top.hasSameContent(as: item) {
            return
        }
        store.insert(item)
        items = store.fetchAll()
        if item.type == .image { applyImageTextSetting() } else { applyAutoTitleSetting() }
    }

    func addWebNote(_ item: ClipItem) {
        store.insert(item)
        items = store.fetchAll()
        applyAutoTitleSetting()
    }

    /// Deletes the entry; `undoDelete()` brings it back until the next delete or `finishDelete()`.
    func delete(_ entry: PanelEntry) {
        finishDelete()
        switch entry {
        case .clip(let item):
            store.delete(item)
            items = store.fetchAll()
            pendingDelete = (item.id, { [store] in store.restore(item) }, { [store] in store.removeStoredFiles(of: [item]) })
        case .snippet(let snippet):
            guard let index = snippets.snippets.firstIndex(where: { $0.id == snippet.id }) else { return }
            snippets.delete(id: snippet.id)
            pendingDelete = (snippet.id, { [snippets] in snippets.restore(snippet, at: index) }, {})
        }
    }

    /// Returns false when there is nothing to undo.
    @discardableResult
    func undoDelete() -> Bool {
        guard let restored = pendingDelete else { return false }
        pendingDelete = nil
        restored.undo()
        items = store.fetchAll()
        selectedIndex = entries.firstIndex { $0.id == restored.id } ?? selectedIndex
        return true
    }

    /// Makes the last delete permanent.
    func finishDelete() {
        pendingDelete?.finish()
        pendingDelete = nil
    }

    func clearHistory(keepPinnedAndFavorites: Bool) {
        store.clear(keepPinnedAndFavorites: keepPinnedAndFavorites)
        items = store.fetchAll()
    }

    func togglePin(_ item: ClipItem) {
        item.isPinned.toggle()
        store.save()
        items = store.fetchAll()
    }

    func toggleFavorite(_ item: ClipItem) {
        item.isFavorite.toggle()
        store.save()
        items = store.fetchAll()
    }

    func setCustomName(_ name: String?, for item: ClipItem) {
        item.customName = name
        store.save()
        items = store.fetchAll()
    }

    func setNote(_ note: String?, for item: ClipItem) {
        item.note = note
        store.save()
        items = store.fetchAll()
    }

    func saveAsSnippet(_ item: ClipItem) {
        guard let text = item.text, !text.isEmpty else { return }
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        snippets.add(name: String(firstLine.prefix(40)), text: text)
    }

    /// Writes the entry to the pasteboard and pastes it into the previously frontmost app.
    func paste(_ entry: PanelEntry, plainText: Bool, dismiss: () -> Void) {
        write(entry, plainText: plainText)
        pasteWhatWasWritten(dismiss: dismiss)
    }

    private func pasteWhatWasWritten(dismiss: () -> Void) {
        dismiss()
        // Without permission the item stays on the pasteboard; show the permissions window instead of failing silently.
        guard !WelcomeLogic.shouldPromptOnPaste(isAccessibilityTrusted: PasteboardWriter.isAccessibilityTrusted) else {
            onAccessibilityNeeded?()
            return
        }
        let target = onRestoreFocus?()
        PasteboardWriter.paste(into: target)
    }

    /// Puts the entry on the pasteboard and closes the panel, leaving the pasting to the user.
    func copy(_ entry: PanelEntry, to pasteboard: NSPasteboard = .general, dismiss: () -> Void) {
        write(entry, plainText: false, to: pasteboard)
        dismiss()
        _ = onRestoreFocus?()
    }

    /// Copies the text that was read from an image.
    func copyImageText(of item: ClipItem, dismiss: () -> Void) {
        guard let text = item.imageText, !text.isEmpty else { return }
        copy(text: text, dismiss: dismiss)
    }

    private func copy(text: String, dismiss: () -> Void) {
        monitor.withoutRecording { PasteboardWriter.writeString(text) }
        dismiss()
        _ = onRestoreFocus?()
    }

    func copyAIResult(dismiss: () -> Void) {
        if let text = ai.result { copy(text: text, dismiss: dismiss) }
    }

    func pasteAIResult(dismiss: () -> Void) {
        guard let text = ai.result else { return }
        monitor.withoutRecording { PasteboardWriter.writeString(text) }
        pasteWhatWasWritten(dismiss: dismiss)
    }

    private func write(_ entry: PanelEntry, plainText: Bool, to pasteboard: NSPasteboard = .general) {
        monitor.withoutRecording {
            switch entry {
            case .clip(let item):
                PasteboardWriter.write(item, plainText: plainText || Prefs.alwaysPlainText, to: pasteboard)
            case .snippet(let snippet):
                PasteboardWriter.writeString(snippet.text, to: pasteboard)
            }
        }
    }

    // MARK: Paste stack

    func togglePasteStack() {
        if pasteStack.isActive { pasteStack.stop() } else { pasteStack.start() }
    }

    /// Pastes the oldest collected item into the frontmost app.
    func pasteNextFromStack() {
        guard !WelcomeLogic.shouldPromptOnPaste(isAccessibilityTrusted: PasteboardWriter.isAccessibilityTrusted) else {
            onAccessibilityNeeded?()
            return
        }
        // A copy made just now belongs in the stack before it is asked for the next item.
        monitor.poll()
        guard let item = pasteStack.next() else {
            NSSound.beep()
            return
        }
        monitor.withoutRecording { PasteboardWriter.write(item, plainText: Prefs.alwaysPlainText) }
        PasteboardWriter.paste(into: nil)
    }

    private func clampSelection() {
        selectedIndex = entries.isEmpty ? 0 : min(max(0, selectedIndex), entries.count - 1)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
