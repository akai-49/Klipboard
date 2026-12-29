import AppKit
import XCTest
@testable import Klipboard

/// What goes into history must come back out unchanged.
final class CopyQualityTests: XCTestCase {
    private static let html = Data("<b>Bold</b> <a href=\"https://example.com\">link</a>".utf8)

    private func scratchPasteboard() -> NSPasteboard {
        let pasteboard = NSPasteboard(name: .init("com.abhishek.klipboard.tests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        return pasteboard
    }

    private func bitmap(width: Int, height: Int) throws -> NSBitmapImageRep {
        try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
    }

    private func pixelWidth(_ data: Data?) -> Int? {
        data.flatMap(NSBitmapImageRep.init(data:))?.pixelsWide
    }

    // MARK: Web formatting

    func testWebCopyKeepsFormatting() throws {
        let source = scratchPasteboard()
        source.setData(Self.html, forType: .html)
        source.setString("Bold link", forType: .string)
        let item = try XCTUnwrap(PasteboardMonitor.makeItem(from: source))

        let target = scratchPasteboard()
        PasteboardWriter.write(item, to: target)
        XCTAssertEqual(target.data(forType: .html), Self.html)
        XCTAssertEqual(target.string(forType: .string), "Bold link")

        PasteboardWriter.write(item, plainText: true, to: target)
        XCTAssertNil(target.data(forType: .html))
        XCTAssertEqual(target.string(forType: .string), "Bold link")
    }

    func testWebCopyOfAnAddressIsStillALink() {
        let source = scratchPasteboard()
        source.setData(Self.html, forType: .html)
        source.setString("https://example.com", forType: .string)
        XCTAssertEqual(PasteboardMonitor.makeItem(from: source)?.type, .url)
    }

    func testHugeHTMLIsSavedAsPlainText() {
        let source = scratchPasteboard()
        source.setData(Data(count: PasteboardMonitor.maxHTMLBytes + 1), forType: .html)
        source.setString("text", forType: .string)
        XCTAssertEqual(PasteboardMonitor.makeItem(from: source)?.type, .text)
    }

    func testDifferentFormattingIsNotADuplicate() {
        let bold = ClipItem(type: .rtf, text: "Hi", html: Data("<b>Hi</b>".utf8))
        let italic = ClipItem(type: .rtf, text: "Hi", html: Data("<i>Hi</i>".utf8))
        XCTAssertFalse(bold.hasSameContent(as: italic))
        XCTAssertTrue(bold.hasSameContent(as: ClipItem(type: .rtf, text: "Hi", html: Data("<b>Hi</b>".utf8))))
    }

    // MARK: Files

    private func file(_ name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("copy-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    /// Terminal's Paste needs text; a file alone pastes nothing there.
    func testCopiedFilesAlsoPasteAsPathsInTerminal() throws {
        let urls = [try file("my doc (1).pdf"), try file("résumé.txt")]
        let target = scratchPasteboard()
        PasteboardWriter.write(ClipItem(type: .file, fileURLStrings: urls.map(\.absoluteString)), to: target)

        let files = target.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(files?.map(\.path), urls.map(\.path), "apps that take files still get them")
        let folders = urls.map { $0.deletingLastPathComponent().path }
        XCTAssertEqual(target.string(forType: .string), "\(folders[0])/my\\ doc\\ \\(1\\).pdf \(folders[1])/résumé.txt")
        XCTAssertEqual(PasteboardMonitor.makeItem(from: target)?.type, .file)
    }

    func testFileNameWithALineBreakIsNotPastedAsText() throws {
        let target = scratchPasteboard()
        let url = try file("a\nrm b")
        PasteboardWriter.write(ClipItem(type: .file, fileURLStrings: [url.absoluteString]), to: target)
        XCTAssertNil(target.string(forType: .string), "a line break would run as a command")
    }

    // MARK: Images

    func testLargePNGIsKeptAndPastedByteForByte() throws {
        let png = try XCTUnwrap(bitmap(width: 2880, height: 100).representation(using: .png, properties: [:]))
        let source = scratchPasteboard()
        source.setData(png, forType: .png)
        let item = try XCTUnwrap(PasteboardMonitor.makeItem(from: source))
        XCTAssertEqual(item.data, png)

        let target = scratchPasteboard()
        PasteboardWriter.write(item, to: target)
        XCTAssertEqual(target.data(forType: .png), png)
        XCTAssertEqual(pixelWidth(target.data(forType: .tiff)), 2880)
    }

    func testLargeUncompressedImageIsNotSkipped() throws {
        let tiff = try XCTUnwrap(bitmap(width: 3000, height: 1500).tiffRepresentation)
        XCTAssertGreaterThan(tiff.count, Prefs.maxItemBytes)
        let source = scratchPasteboard()
        source.setData(tiff, forType: .tiff)

        let item = try XCTUnwrap(PasteboardMonitor.makeItem(from: source))
        XCTAssertEqual(pixelWidth(item.data), 3000)
        XCTAssertLessThanOrEqual(try XCTUnwrap(item.data).count, Prefs.maxItemBytes)
    }

    func testImageOverTheItemLimitIsShrunkInsteadOfSkipped() throws {
        // Noise barely compresses, so the full-size PNG stays over 15 MB.
        let noisy = try bitmap(width: 2600, height: 2000)
        arc4random_buf(try XCTUnwrap(noisy.bitmapData), noisy.bytesPerRow * noisy.pixelsHigh)
        let png = try XCTUnwrap(noisy.representation(using: .png, properties: [:]))
        XCTAssertGreaterThan(png.count, Prefs.maxItemBytes)
        let source = scratchPasteboard()
        source.setData(png, forType: .png)

        let item = try XCTUnwrap(PasteboardMonitor.makeItem(from: source))
        XCTAssertLessThanOrEqual(try XCTUnwrap(item.data).count, Prefs.maxItemBytes)
    }

    func testPreviewIsScaledDownButReportsOriginalSize() throws {
        let png = try XCTUnwrap(bitmap(width: 3000, height: 1500).representation(using: .png, properties: [:]))
        let loaded = try XCTUnwrap(ClipImageLoader.decode(png, maxPixels: 1600))
        XCTAssertEqual(loaded.image.size, NSSize(width: 1600, height: 800))
        XCTAssertEqual([loaded.pixelWidth, loaded.pixelHeight], [3000, 1500])
        XCTAssertNil(ClipImageLoader.decode(Data([1, 2, 3]), maxPixels: 1600))
    }
}
