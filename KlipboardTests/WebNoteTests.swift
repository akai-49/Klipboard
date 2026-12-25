import XCTest
@testable import Klipboard

@MainActor
final class WebNoteTests: XCTestCase {
    private var folder: URL!
    private var store: ClipboardStore!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("webnotes-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = ClipboardStore(folder: folder)
    }

    override func tearDownWithError() throws {
        store.waitForDisk()
        try FileManager.default.removeItem(at: folder)
    }

    private func note(
        _ text: String,
        comment: String?,
        url: String = "https://a.com",
        title: String? = "A"
    ) -> ClipItem {
        ClipItem.webNote(text: text, note: comment, pageURL: url, pageTitle: title, browser: "Safari")!
    }

    func testWebNoteNeedsAWebPage() {
        XCTAssertNotNil(ClipItem.webNote(text: "q", note: nil, pageURL: "https://a.com", pageTitle: nil, browser: nil))
        for bad in ["javascript:alert(1)", "file:///etc/passwd", "chrome://settings", ""] {
            XCTAssertNil(ClipItem.webNote(text: "q", note: nil, pageURL: bad, pageTitle: nil, browser: nil))
        }
    }

    func testNoSelectionUsesPageTitle() {
        XCTAssertEqual(ClipItem.webNote(text: " ", note: "read later", pageURL: "https://a.com", pageTitle: "A", browser: nil)?.text, "A")
    }

    func testLongCommentIsCut() {
        let longComment = String(repeating: "a", count: Prefs.maxTextLength + 500)
        let trimmed = ClipItem.webNote(text: "quote", note: longComment, pageURL: "https://a.com", pageTitle: "A", browser: nil)
        XCTAssertEqual(trimmed?.note?.count, Prefs.maxTextLength)

        let empty = ClipItem.webNote(text: "quote", note: "", pageURL: "https://a.com", pageTitle: "A", browser: nil)
        XCTAssertNil(empty?.note)

        let blank = ClipItem.webNote(text: "quote", note: "   \n\t ", pageURL: "https://a.com", pageTitle: "A", browser: nil)
        XCTAssertNil(blank?.note)
    }

    func testSameQuoteWithAnotherCommentIsKept() {
        store.insert(note("quote", comment: "one"))
        store.insert(note("quote", comment: "two"))
        XCTAssertEqual(store.fetchAll().count, 2)
        store.insert(note("quote", comment: "two"))
        XCTAssertEqual(store.fetchAll().count, 2)
    }

    func testCopyingTheQuoteDoesNotChangeTheNote() {
        store.insert(note("quote", comment: "one"))
        store.insert(ClipItem(type: .text, text: "quote"))
        XCTAssertEqual(store.fetchAll().filter(\.isWebNote).count, 1)
        XCTAssertEqual(store.fetchAll().count, 2)
    }

    func testNotesSurviveCleaning() {
        store.maxHistory = 1
        store.insert(note("keep", comment: nil))
        (0..<3).forEach { store.insert(ClipItem(type: .text, text: "\($0)")) }
        store.removeItems(olderThan: .distantFuture)
        store.clear(keepPinnedAndFavorites: false)
        XCTAssertEqual(store.fetchAll().map(\.text), ["keep"])
    }

    func testOldHistoryStillLoads() throws {
        let legacyJSON = """
        [
          {
            "id": "\(UUID().uuidString)",
            "typeRaw": "text",
            "createdAt": 0,
            "isPinned": false,
            "isFavorite": false,
            "text": "old"
          }
        ]
        """
        try Data(legacyJSON.utf8).write(to: folder.appendingPathComponent("history.json"))

        let reloaded = ClipboardStore(folder: folder)
        let items = reloaded.fetchAll()
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.text, "old")
        XCTAssertNil(items.first?.pageURL)
        XCTAssertFalse(items.first?.isWebNote ?? true)
    }

    func testBackupKeepsPageFields() throws {
        let item = note("quote", comment: "important", url: "https://example.com/post", title: "Post")
        store.insert(item)
        store.waitForDisk()

        let backupURL = folder.appendingPathComponent("backup.klipboard")
        try HistoryArchiver.exportArchive(store: store, snippetStore: SnippetStore(fileURL: nil), to: backupURL)

        let restoreFolder = FileManager.default.temporaryDirectory.appendingPathComponent("webnotes-restore-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: restoreFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: restoreFolder) }

        let restoredStore = ClipboardStore(folder: restoreFolder)
        defer { restoredStore.waitForDisk() }
        try HistoryArchiver.importArchive(from: backupURL, store: restoredStore, snippetStore: SnippetStore(fileURL: nil))

        let restored = try XCTUnwrap(restoredStore.fetchAll().first)
        XCTAssertEqual(restored.pageURL, "https://example.com/post")
        XCTAssertEqual(restored.pageTitle, "Post")
        XCTAssertEqual(restored.note, "important")
        XCTAssertTrue(restored.isWebNote)
    }

    func testNotesTabShowsOnlyNotes() {
        let vm = ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil), startMonitoring: false)
        let saved = note("quote", comment: nil)
        vm.addWebNote(saved)
        vm.capture(ClipItem(type: .text, text: "plain text"))

        vm.filter = .notes

        XCTAssertEqual(vm.entries.map(\.id), [saved.id])
    }

    func testSearchFindsPageTitleAndAddress() {
        let vm = ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil), startMonitoring: false)
        let byTitle = note("pricing quote", comment: nil, url: "https://example.com/a", title: "Stripe Billing")
        let byURL = note("webhook quote", comment: nil, url: "https://stripe.com/docs", title: "Docs")
        let other = note("other quote", comment: nil, url: "https://example.com/b", title: "Other")
        vm.addWebNote(byTitle)
        vm.addWebNote(byURL)
        vm.addWebNote(other)

        vm.filter = .notes
        vm.searchText = "stripe"

        XCTAssertEqual(Set(vm.entries.map(\.id)), [byTitle.id, byURL.id])
        XCTAssertTrue(byTitle.searchableText.localizedCaseInsensitiveContains("stripe"))
        XCTAssertTrue(byURL.searchableText.localizedCaseInsensitiveContains("stripe"))
    }

    func testNoteIsNotAddedToPasteStack() {
        let vm = ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil), startMonitoring: false)
        vm.togglePasteStack()
        vm.addWebNote(note("quote", comment: nil))

        XCTAssertTrue(vm.pasteStack.queue.isEmpty)
    }
}
