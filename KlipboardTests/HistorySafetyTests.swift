import AppKit
import XCTest
@testable import Klipboard

/// Damaged files and undo: nothing the user saved may vanish without a way back.
@MainActor
final class HistorySafetyTests: XCTestCase {
    private var folder: URL!
    private var stores: [ClipboardStore] = []

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("safety-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        stores.forEach { $0.waitForDisk() }
        try FileManager.default.removeItem(at: folder)
    }

    private func makeStore() -> ClipboardStore {
        let store = ClipboardStore(folder: folder)
        stores.append(store)
        return store
    }

    private func damagedFiles(_ name: String) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("\(name).damaged-") }
    }

    // MARK: Damaged files

    func testDamagedHistoryIsMovedAsideBeforeSaving() throws {
        let broken = Data("[{\"id\": broken".utf8)
        try broken.write(to: folder.appendingPathComponent("history.json"))

        let store = makeStore()
        store.insert(ClipItem(type: .text, text: "new copy"))
        store.waitForDisk()

        let moved = try damagedFiles("history")
        XCTAssertEqual(moved.count, 1)
        XCTAssertEqual(try moved.first.map { try Data(contentsOf: $0) }, broken)
        XCTAssertEqual(store.damagedFile?.lastPathComponent, moved.first?.lastPathComponent)
    }

    func testImagesSurviveLaunchesWhileDamagedHistoryExists() throws {
        try Data("broken".utf8).write(to: folder.appendingPathComponent("history.json"))
        let images = folder.appendingPathComponent("images", isDirectory: true)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        let image = images.appendingPathComponent("kept.png")
        try Data([1, 2, 3]).write(to: image)

        let first = makeStore()
        first.insert(ClipItem(type: .text, text: "new copy"))
        first.waitForDisk()
        let second = makeStore()
        second.waitForDisk()

        XCTAssertEqual(second.fetchAll().compactMap(\.text), ["new copy"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))
    }

    func testDamagedSnippetsAreMovedAside() throws {
        let file = folder.appendingPathComponent("snippets.json")
        try Data("broken".utf8).write(to: file)

        let store = SnippetStore(fileURL: file)
        store.add(name: "New", text: "text")

        XCTAssertEqual(try damagedFiles("snippets").count, 1)
        XCTAssertEqual(SnippetStore(fileURL: file).snippets.map(\.name), ["New"])
    }

    func testMissingHistoryIsNotReportedAsDamaged() throws {
        let store = makeStore()
        XCTAssertNil(store.damagedFile)
        XCTAssertTrue(try damagedFiles("history").isEmpty)
    }

    // MARK: Undo

    func testUndoRestoresDeletedImageWithItsFile() throws {
        let store = makeStore()
        let model = ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil))
        model.capture(ClipItem(type: .image, data: Data([1, 2, 3])))
        let item = try XCTUnwrap(model.items.first)

        model.delete(.clip(item))
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(model.undoDelete())

        store.waitForDisk()
        XCTAssertEqual(model.items.map(\.id), [item.id])
        XCTAssertEqual(item.payload(in: store.currentImagesFolder), Data([1, 2, 3]))
        XCTAssertFalse(model.undoDelete(), "only one step")
    }

    func testClosingThePanelMakesDeleteFinal() throws {
        let store = makeStore()
        let model = ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil))
        model.capture(ClipItem(type: .image, data: Data([1, 2, 3])))
        let item = try XCTUnwrap(model.items.first)

        model.delete(.clip(item))
        model.finishDelete()
        store.waitForDisk()

        XCTAssertFalse(model.undoDelete())
        XCTAssertNil(item.payload(in: store.currentImagesFolder), "file removed")
    }

    func testSecondDeleteFinishesTheFirst() throws {
        let store = makeStore()
        let model = ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil))
        model.capture(ClipItem(type: .image, data: Data([1])))
        model.capture(ClipItem(type: .image, data: Data([2])))
        let (newer, older) = (model.items[0], model.items[1])

        model.delete(.clip(older))
        model.delete(.clip(newer))
        store.waitForDisk()

        XCTAssertNil(older.payload(in: store.currentImagesFolder))
        XCTAssertTrue(model.undoDelete())
        XCTAssertEqual(model.items.map(\.id), [newer.id])
    }

    func testUndoPutsSnippetBackInPlace() {
        let snippets = SnippetStore(fileURL: nil)
        let names = ["a", "b", "c"]
        names.forEach { snippets.add(name: $0, text: $0) }
        let model = ClipboardViewModel(store: ClipboardStore(inMemory: true), snippets: snippets)

        model.delete(.snippet(snippets.snippets[1]))
        XCTAssertEqual(snippets.snippets.map(\.name), ["a", "c"])
        XCTAssertTrue(model.undoDelete())
        XCTAssertEqual(snippets.snippets.map(\.name), names)
    }

    // MARK: Backups

    func testImportingRepeatedItemsKeepsOne() {
        let store = makeStore()
        let item = ClipItem(type: .text, text: "twice in the backup")
        store.importItems([item, item])
        XCTAssertEqual(store.fetchAll().count, 1)
    }

    func testExportReplacesOldBackupOnlyWhenItSucceeds() throws {
        let backup = folder.appendingPathComponent("backup.klipboard")
        let old = Data("old backup".utf8)
        try old.write(to: backup)
        func export() throws {
            try HistoryArchiver.exportArchive(items: [ClipItem(type: .text, text: "a")], snippets: [], imagesFolder: folder, filesFolder: folder, to: backup)
        }
        // A folder in the way makes writing the new backup fail.
        let blocker = backup.appendingPathExtension("partial")
        try FileManager.default.createDirectory(at: blocker.appendingPathComponent("x"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try export())
        XCTAssertEqual(try Data(contentsOf: backup), old)

        try? FileManager.default.removeItem(at: blocker)
        try export()
        XCTAssertEqual(try Data(contentsOf: backup).prefix(2), Data("PK".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: blocker.path))
    }
}
