import AppKit
import XCTest
@testable import Klipboard

/// Reading, searching and copying text found inside images, plus copy without pasting.
@MainActor
final class ImageTextTests: XCTestCase {
    private let store = ClipboardStore(inMemory: true)
    private lazy var model = ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil))

    private func image(saying text: String) throws -> Data {
        let image = NSImage(size: NSSize(width: 600, height: 120), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            (text as NSString).draw(at: NSPoint(x: 20, y: 35), withAttributes: [
                .font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black,
            ])
            return true
        }
        return try XCTUnwrap(image.tiffRepresentation)
    }

    func testReadsTextInImage() throws {
        let text = ImageTextReader.text(in: try image(saying: "Invoice 4821"))
        XCTAssertTrue(text.contains("Invoice"), text)
        XCTAssertTrue(text.contains("4821"), text)
    }

    func testScannerReadsExistingImagesThenStops() async throws {
        store.insert(ClipItem(type: .image, data: try image(saying: "Hello World")))
        store.insert(ClipItem(type: .image, data: Data([1, 2, 3])))
        let scanner = ImageTextScanner(store: store, pause: .zero)

        await scanner.scan()?.value

        XCTAssertEqual(store.fetchAll().map(\.imageText), ["", "Hello World"], "unreadable images aren't retried")
        XCTAssertNil(scanner.scan(), "nothing left to read")
    }

    func testTurningImageTextOffForgetsIt() {
        let item = ClipItem(type: .image)
        item.imageText = "secret"
        store.insert(item)
        ImageTextScanner(store: store).forget()
        XCTAssertNil(item.imageText)
    }

    func testSearchFindsImageByItsText() {
        let item = ClipItem(type: .image)
        item.imageText = "Boarding pass GATE 12"
        model.capture(item)
        model.searchText = "gate 12"
        XCTAssertEqual(model.entries.map(\.id), [item.id])
        model.searchText = "hotel"
        XCTAssertTrue(model.entries.isEmpty)
    }

    func testCopyPutsItemOnPasteboardAndClosesPanel() {
        let pasteboard = NSPasteboard(name: .init("com.abhishek.klipboard.tests.\(UUID().uuidString)"))
        var isClosed = false
        model.copy(.clip(ClipItem(type: .text, text: "copied")), to: pasteboard) { isClosed = true }
        XCTAssertEqual(pasteboard.string(forType: .string), "copied")
        XCTAssertTrue(isClosed)
    }

    func testHistoryFromBefore050StillLoads() throws {
        let json = """
        [{"id":"6F9619FF-8B86-4D01-B42D-00CF4FC964FF","typeRaw":"rtf","createdAt":788000000,"isPinned":true,"isFavorite":false,"text":"old","data":"e1xydGYxfQ=="}]
        """
        let item = try XCTUnwrap(JSONDecoder().decode([ClipItem].self, from: Data(json.utf8)).first)
        XCTAssertEqual(item.text, "old")
        XCTAssertNil(item.html)
        XCTAssertNil(item.imageText)
    }

    func testCommandCLeavesSelectedSearchTextAlone() {
        let editor = NSTextView(frame: .zero)
        editor.string = "query"
        editor.setSelectedRange(NSRange(location: 5, length: 0))
        XCTAssertFalse(AppCoordinator.hasSelectedText(editor))
        editor.selectAll(nil)
        XCTAssertTrue(AppCoordinator.hasSelectedText(editor))
        XCTAssertFalse(AppCoordinator.hasSelectedText(nil))
    }
}
