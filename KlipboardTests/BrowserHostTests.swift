import Foundation
import XCTest
@testable import Klipboard

final class BrowserHostTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("browser-host-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeHost(isAppRunning: Bool = true, isEnabled: Bool = true) -> (host: BrowserHost, inbox: NoteInbox) {
        let inbox = NoteInbox(folder: folder.appendingPathComponent("inbox", isDirectory: true))
        let reader = HistoryReader(folder: folder)
        let host = BrowserHost(
            inbox: inbox,
            reader: reader,
            isAppRunning: { isAppRunning },
            isEnabled: { isEnabled }
        )
        return (host, inbox)
    }

    private func send(_ payload: [String: Any], to host: BrowserHost) throws -> [String: Any] {
        let requestData = try JSONSerialization.data(withJSONObject: payload)
        let replyData = host.reply(to: requestData)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: replyData) as? [String: Any])
    }

    private func writeHistory(_ items: [ClipItem]) throws {
        let data = try JSONEncoder().encode(items)
        try data.write(to: folder.appendingPathComponent("history.json"), options: .atomic)
    }

    func testStartsOnlyForBrowsers() {
        XCTAssertTrue(BrowserHost.isBrowserLaunch(["K", "chrome-extension://abc/"]))
        XCTAssertTrue(BrowserHost.isBrowserLaunch(["K", "/x/com.abhishek.klipboard.json", "klipboard@klipboard-beryl.vercel.app"]))
        XCTAssertFalse(BrowserHost.isBrowserLaunch(["K"]))
        XCTAssertFalse(BrowserHost.isBrowserLaunch(["K", "--mcp"]))
    }

    func testNoteMovedFromTheBrowserKeepsItsDate() throws {
        let (host, inbox) = makeHost()
        let note: [String: Any] = ["type": "save", "text": "q", "url": "https://example.com/a", "title": "A", "savedAt": 1_700_000_000_000.0]
        XCTAssertEqual(try send(note, to: host)["ok"] as? Bool, true)
        XCTAssertEqual(inbox.waiting().first?.createdAt, Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testSaveWritesToInbox() throws {
        let (host, inbox) = makeHost(isAppRunning: true)
        let reply = try send([
            "type": "save",
            "text": "Important quote",
            "note": "read later",
            "url": "https://example.com/post",
            "title": "Post",
            "browser": "Chrome",
        ], to: host)

        XCTAssertEqual(reply["ok"] as? Bool, true)
        XCTAssertEqual(reply["running"] as? Bool, true)

        var saved: [SavedNote] = []
        inbox.empty { saved.append(contentsOf: $0) }
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.first?.text, "Important quote")
        XCTAssertEqual(saved.first?.note, "read later")
        XCTAssertEqual(saved.first?.pageURL, "https://example.com/post")
        XCTAssertEqual(saved.first?.pageTitle, "Post")
        XCTAssertEqual(saved.first?.browser, "Chrome")
    }

    func testSaveRefusesNonWebPage() throws {
        let (host, inbox) = makeHost()
        let reply = try send([
            "type": "save",
            "text": "quote",
            "url": "chrome://settings",
        ], to: host)

        XCTAssertEqual(reply["ok"] as? Bool, false)
        var saved: [SavedNote] = []
        inbox.empty { saved.append(contentsOf: $0) }
        XCTAssertTrue(saved.isEmpty)
    }

    func testRefusesWhenBrowserNotesAreOff() throws {
        let (host, inbox) = makeHost(isEnabled: false)
        let expectedError = "Browser notes are off. Open Klipboard, go to Settings → Connect and turn on browser notes."

        let pingReply = try send(["type": "ping"], to: host)
        XCTAssertEqual(pingReply["ok"] as? Bool, true)

        let saveReply = try send([
            "type": "save",
            "text": "Blocked quote",
            "url": "https://example.com/post",
        ], to: host)
        XCTAssertEqual(saveReply["ok"] as? Bool, false)
        XCTAssertEqual(saveReply["error"] as? String, expectedError)

        var saved: [SavedNote] = []
        inbox.empty { saved.append(contentsOf: $0) }
        XCTAssertTrue(saved.isEmpty)

        let listReply = try send(["type": "list", "url": "https://example.com/post"], to: host)
        XCTAssertEqual(listReply["ok"] as? Bool, false)
        XCTAssertEqual(listReply["error"] as? String, expectedError)
    }

    func testListIgnoresPageFragment() throws {
        let item = try XCTUnwrap(ClipItem.webNote(
            text: "Highlighted text",
            note: "comment",
            pageURL: "https://a.com/p#x",
            pageTitle: "Page",
            browser: "Safari"
        ))
        let other = try XCTUnwrap(ClipItem.webNote(
            text: "Other page",
            note: nil,
            pageURL: "https://a.com/other",
            pageTitle: "Other",
            browser: "Safari"
        ))
        try writeHistory([item, other])

        let (host, _) = makeHost()
        let reply = try send(["type": "list", "url": "https://a.com/p"], to: host)

        XCTAssertEqual(reply["ok"] as? Bool, true)
        let notes = try XCTUnwrap(reply["notes"] as? [[String: Any]])
        XCTAssertEqual(notes.count, 1)
        XCTAssertEqual(notes.first?["text"] as? String, "Highlighted text")
        XCTAssertEqual(notes.first?["note"] as? String, "comment")
        let dateString = try XCTUnwrap(notes.first?["date"] as? String)
        XCTAssertNotNil(ISO8601DateFormatter().date(from: dateString))
    }

    func testListIsLimited() throws {
        let longText = String(repeating: "a", count: 800)
        let items = try (0..<30).map { index in
            try XCTUnwrap(ClipItem.webNote(
                text: "\(index)-\(longText)",
                note: nil,
                pageURL: "https://a.com/p",
                pageTitle: "Page",
                browser: "Firefox",
                createdAt: Date(timeIntervalSince1970: TimeInterval(index))
            ))
        }
        try writeHistory(items)

        let (host, _) = makeHost()
        let reply = try send(["type": "list", "url": "https://a.com/p"], to: host)

        XCTAssertEqual(reply["ok"] as? Bool, true)
        let notes = try XCTUnwrap(reply["notes"] as? [[String: Any]])
        XCTAssertEqual(notes.count, 20)
        for note in notes {
            let text = try XCTUnwrap(note["text"] as? String)
            XCTAssertLessThanOrEqual(text.count, 500)
        }
    }

    func testListReplyStaysSmall() throws {
        let longComment = String(repeating: "c", count: 100_000)
        let items = try (0..<30).map { index in
            try XCTUnwrap(ClipItem.webNote(
                text: "Quote \(index)",
                note: longComment,
                pageURL: "https://a.com/p",
                pageTitle: "Page",
                browser: "Firefox",
                createdAt: Date(timeIntervalSince1970: TimeInterval(index))
            ))
        }
        try writeHistory(items)

        let (host, _) = makeHost()
        let requestData = try JSONSerialization.data(withJSONObject: ["type": "list", "url": "https://a.com/p"])
        let replyData = host.reply(to: requestData)
        XCTAssertLessThan(replyData.count, 1_048_576)

        let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: replyData) as? [String: Any])
        XCTAssertEqual(reply["ok"] as? Bool, true)
        let notes = try XCTUnwrap(reply["notes"] as? [[String: Any]])
        XCTAssertEqual(notes.count, 20)
        for note in notes {
            let comment = try XCTUnwrap(note["note"] as? String)
            XCTAssertLessThanOrEqual(comment.count, 500)
        }
    }

    func testDamagedHistoryIsLeftAlone() throws {
        let historyURL = folder.appendingPathComponent("history.json")
        let damagedBytes = Data("{not valid json".utf8)
        try damagedBytes.write(to: historyURL)

        let items = HistoryReader(folder: folder).items()

        XCTAssertTrue(items.isEmpty)
        XCTAssertEqual(try Data(contentsOf: historyURL), damagedBytes)
        let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(contents, ["history.json"])
    }

    func testMessageOverOneMegabyteIsRefused() throws {
        // The whole message is there, so only the size limit can refuse it.
        func read(_ count: Int) throws -> Data? {
            let file = folder.appendingPathComponent("message")
            try BrowserHost.frame(Data(count: count)).write(to: file)
            return BrowserHost.readMessage(from: try FileHandle(forReadingFrom: file))
        }
        XCTAssertEqual(try read(1_048_576)?.count, 1_048_576)
        XCTAssertNil(try read(1_048_577))
    }
}
