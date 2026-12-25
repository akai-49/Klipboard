import XCTest
@testable import Klipboard

final class NoteInboxTests: XCTestCase {
    private var tempFolder: URL!

    override func setUp() {
        super.setUp()
        tempFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("NoteInboxTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempFolder)
        super.tearDown()
    }

    func testNotesWaitUntilTheAppReadsThem() throws {
        let writer = NoteInbox(folder: tempFolder)
        let newer = SavedNote(
            text: "Second quote",
            note: nil,
            pageURL: "https://example.com/2",
            pageTitle: "Two",
            browser: "Safari",
            createdAt: Date(timeIntervalSince1970: 200)
        )
        let older = SavedNote(
            text: "First quote",
            note: "Important",
            pageURL: "https://example.com/1",
            pageTitle: "One",
            browser: "Firefox",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        try writer.add(newer)
        try writer.add(older)

        let reader = NoteInbox(folder: tempFolder)
        var received: [SavedNote] = []
        reader.empty { received.append(contentsOf: $0) }

        XCTAssertEqual(received, [older, newer])
        let remaining = try FileManager.default.contentsOfDirectory(
            at: tempFolder,
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension.lowercased() == "json" }
        XCTAssertTrue(remaining.isEmpty)
    }

    func testBrokenFileIsSetAsideNotRetried() throws {
        let inbox = NoteInbox(folder: tempFolder)
        let good = SavedNote(
            text: "Valid quote",
            note: nil,
            pageURL: "https://example.com",
            pageTitle: "Example",
            browser: "Chrome"
        )
        try inbox.add(good)

        let brokenURL = tempFolder.appendingPathComponent("x.json")
        try Data("not valid json".utf8).write(to: brokenURL)

        var received: [SavedNote] = []
        inbox.empty { received.append(contentsOf: $0) }

        XCTAssertEqual(received, [good])
        XCTAssertFalse(FileManager.default.fileExists(atPath: brokenURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempFolder.appendingPathComponent("x.json.bad").path))

        inbox.empty { received.append(contentsOf: $0) }
        XCTAssertEqual(received.count, 1)
    }

    func testAllNotesAreSavedBeforeFilesAreDeleted() throws {
        let inbox = NoteInbox(folder: tempFolder)
        for index in 1...3 {
            let note = SavedNote(
                text: "Quote \(index)",
                note: nil,
                pageURL: "https://example.com/\(index)",
                pageTitle: "Page \(index)",
                browser: "Safari",
                createdAt: Date(timeIntervalSince1970: TimeInterval(index * 100))
            )
            try inbox.add(note)
        }

        var saveCalls = 0
        inbox.empty { notes in
            saveCalls += 1
            XCTAssertEqual(notes.count, 3)
            let files = (try? FileManager.default.contentsOfDirectory(
                at: tempFolder,
                includingPropertiesForKeys: nil
            ).filter { $0.pathExtension.lowercased() == "json" }) ?? []
            XCTAssertEqual(files.count, 3)
        }

        XCTAssertEqual(saveCalls, 1)
        let remaining = try FileManager.default.contentsOfDirectory(
            at: tempFolder,
            includingPropertiesForKeys: nil
        ).filter { $0.pathExtension.lowercased() == "json" }
        XCTAssertTrue(remaining.isEmpty)
    }

    func testReadingWaitingNotesChangesNothing() throws {
        let inboxFolder = tempFolder.appendingPathComponent("inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: inboxFolder, withIntermediateDirectories: true)
        let brokenURL = inboxFolder.appendingPathComponent("x.json")
        let brokenBytes = Data("not valid json".utf8)
        try brokenBytes.write(to: brokenURL)

        let inbox = NoteInbox(folder: inboxFolder)
        XCTAssertTrue(inbox.waiting().isEmpty)
        XCTAssertTrue(HistoryReader(folder: tempFolder).items().isEmpty)

        XCTAssertEqual(try Data(contentsOf: brokenURL), brokenBytes)
        let contents = try FileManager.default.contentsOfDirectory(atPath: inboxFolder.path)
        XCTAssertEqual(contents, ["x.json"])
    }

    func testWatchReportsANewNote() throws {
        let inbox = NoteInbox(folder: tempFolder)
        let exp = expectation(description: "watch reports new note")
        exp.assertForOverFulfill = false

        inbox.watch {
            exp.fulfill()
        }
        defer { inbox.stop() }

        let note = SavedNote(
            text: "Watched quote",
            note: nil,
            pageURL: "https://example.com",
            pageTitle: nil,
            browser: nil
        )
        try inbox.add(note)

        wait(for: [exp], timeout: 2.0)
    }
}
