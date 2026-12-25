import AppKit
import XCTest
@testable import Klipboard

final class PasteboardMonitorTests: XCTestCase {
    private func scratchPasteboard() -> NSPasteboard {
        NSPasteboard(name: .init("com.abhishek.klipboard.tests.\(UUID().uuidString)"))
    }

    func testDetectsPlainText() {
        let pb = scratchPasteboard()
        pb.clearContents()
        pb.setString("hello world", forType: .string)

        let item = PasteboardMonitor.makeItem(from: pb)
        XCTAssertEqual(item?.type, .text)
        XCTAssertEqual(item?.text, "hello world")
    }

    func testSkipsPasswordManagerContent() {
        let pb = scratchPasteboard()
        pb.clearContents()
        pb.declareTypes([.string, .init("org.nspasteboard.ConcealedType")], owner: nil)
        pb.setString("hunter2", forType: .string)

        XCTAssertNil(PasteboardMonitor.makeItem(from: pb))
    }

    @MainActor
    func testOwnWritesAreSkippedButCopiesAroundThemAreKept() {
        let pb = scratchPasteboard()
        func copy(_ text: String) { pb.clearContents(); pb.setString(text, forType: .string) }
        let monitor = PasteboardMonitor(pasteboard: pb)
        var recorded: [String?] = []
        monitor.onNewItem = { recorded.append($0.text) }

        copy("just before")
        monitor.withoutRecording { copy("pasted by Klipboard") }
        monitor.poll()
        copy("just after")
        monitor.poll()

        XCTAssertEqual(recorded, ["just before", "just after"])
    }

    func testDetectsURL() {
        let pb = scratchPasteboard()
        pb.clearContents()
        pb.setString("https://example.com", forType: .string)

        let item = PasteboardMonitor.makeItem(from: pb)
        XCTAssertEqual(item?.type, .url)
    }

    func testRejectsTextWithSpacesAsURL() {
        let pb = scratchPasteboard()
        pb.clearContents()
        pb.setString("https://example.com is a great site", forType: .string)

        let item = PasteboardMonitor.makeItem(from: pb)
        XCTAssertEqual(item?.type, .text)
    }

    func testPrioritizesRTFOverFallbackImage() throws {
        let pb = scratchPasteboard()
        pb.clearContents()
        let attr = NSAttributedString(string: "Rich Hello")
        let rtfData = try attr.data(from: NSRange(location: 0, length: attr.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        pb.setData(rtfData, forType: .rtf)
        pb.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)

        let item = PasteboardMonitor.makeItem(from: pb)
        XCTAssertEqual(item?.type, .rtf)
        XCTAssertEqual(item?.text, "Rich Hello")
    }

    func testEmptyPasteboardYieldsNoItem() {
        let pb = scratchPasteboard()
        pb.clearContents()
        XCTAssertNil(PasteboardMonitor.makeItem(from: pb))
    }

    @MainActor
    func testPinnedItemsSortFirstAndFileDeduplicationUsesFullURL() {
        let store = ClipboardStore(inMemory: true)
        let vm = ClipboardViewModel(store: store, snippets: SnippetStore(fileURL: nil))

        let fileA = ClipItem(type: .file, text: "README.md", fileURLString: "file:///folderA/README.md")
        let fileB = ClipItem(type: .file, text: "README.md", fileURLString: "file:///folderB/README.md")

        vm.capture(fileA)
        vm.capture(fileB)
        XCTAssertEqual(vm.items.count, 2)

        vm.togglePin(fileA)
        XCTAssertEqual(vm.items.first?.fileURLString, "file:///folderA/README.md")
    }

    func testSavedPasswordIsMarkedPrivate() {
        let previous = UserDefaults.standard.object(forKey: Prefs.Key.skipConcealed)
        UserDefaults.standard.set(false, forKey: Prefs.Key.skipConcealed)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: Prefs.Key.skipConcealed)
            } else {
                UserDefaults.standard.removeObject(forKey: Prefs.Key.skipConcealed)
            }
        }

        let pb = scratchPasteboard()
        pb.clearContents()
        pb.declareTypes([.string, .init("org.nspasteboard.ConcealedType")], owner: nil)
        pb.setString("hunter2", forType: .string)

        let item = PasteboardMonitor.makeItem(from: pb)
        XCTAssertEqual(item?.text, "hunter2")
        XCTAssertEqual(item?.isPrivate, true)
    }
}
