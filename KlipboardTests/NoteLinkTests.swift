import XCTest
@testable import Klipboard

final class NoteLinkTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Prefs.registerDefaults()
    }

    func testReadsNoteLink() throws {
        let url = try XCTUnwrap(URL(string: "klipboard://note?url=https%3A%2F%2Fa.com&title=A%26B&text=caf%C3%A9"))
        let note = try XCTUnwrap(NoteLink.note(from: url))

        XCTAssertEqual(note.pageURL, "https://a.com")
        XCTAssertEqual(note.pageTitle, "A&B")
        XCTAssertEqual(note.text, "café")
    }

    func testRefusesOtherLinks() throws {
        let deleteURL = try XCTUnwrap(URL(string: "klipboard://delete?url=https%3A%2F%2Fa.com&text=hi"))
        XCTAssertNil(NoteLink.note(from: deleteURL))

        let missingURL = try XCTUnwrap(URL(string: "klipboard://note?title=A&text=hello"))
        XCTAssertNil(NoteLink.note(from: missingURL))

        let jsURL = try XCTUnwrap(URL(string: "klipboard://note?url=javascript%3Aalert(1)&text=hello"))
        XCTAssertNil(NoteLink.note(from: jsURL))

        let ftpURL = try XCTUnwrap(URL(string: "klipboard://note?url=ftp%3A%2F%2Fa.com%2Fx&text=hello"))
        XCTAssertNil(NoteLink.note(from: ftpURL))
    }

    func testLongTextIsCut() throws {
        let longText = String(repeating: "a", count: 200_000)
        var components = URLComponents()
        components.scheme = "klipboard"
        components.host = "note"
        components.queryItems = [
            URLQueryItem(name: "url", value: "https://a.com"),
            URLQueryItem(name: "text", value: longText),
        ]
        let url = try XCTUnwrap(components.url)
        let note = try XCTUnwrap(NoteLink.note(from: url))

        XCTAssertEqual(note.text.count, Prefs.maxTextLength)
    }
}
