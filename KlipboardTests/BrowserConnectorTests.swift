import XCTest
@testable import Klipboard

final class BrowserConnectorTests: XCTestCase {
    private var tempHome: URL!
    private var executable: URL!

    override func setUpWithError() throws {
        tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempHome, withIntermediateDirectories: true)
        executable = tempHome.appendingPathComponent("KlipboardHelper")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempHome)
    }

    func testWritesOnlyForInstalledBrowsers() throws {
        try makeBrowserDir("Google/Chrome")
        try makeBrowserDir("Firefox")

        let connector = BrowserConnector(home: tempHome, executable: executable)
        XCTAssertEqual(connector.installed, ["Chrome", "Firefox"])

        try connector.connect()

        XCTAssertTrue(FileManager.default.fileExists(atPath: manifestURL("Google/Chrome").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: manifestURL("Mozilla").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: appSupport.appendingPathComponent("BraveSoftware").path))
    }

    func testChromeAndFirefoxUseTheirOwnKeys() throws {
        try makeBrowserDir("Google/Chrome")
        try makeBrowserDir("Firefox")

        try BrowserConnector(home: tempHome, executable: executable).connect()

        let chrome = try readJSON(at: manifestURL("Google/Chrome"))
        XCTAssertEqual(chrome["name"] as? String, "com.abhishek.klipboard")
        XCTAssertEqual(chrome["type"] as? String, "stdio")
        XCTAssertEqual(chrome["path"] as? String, executable.path)
        XCTAssertEqual(
            chrome["allowed_origins"] as? [String],
            BrowserConnector.chromeIDs.map { "chrome-extension://\($0)/" }
        )
        XCTAssertNil(chrome["allowed_extensions"])

        let firefox = try readJSON(at: manifestURL("Mozilla"))
        XCTAssertEqual(firefox["name"] as? String, "com.abhishek.klipboard")
        XCTAssertEqual(firefox["type"] as? String, "stdio")
        XCTAssertEqual(firefox["path"] as? String, executable.path)
        XCTAssertEqual(firefox["allowed_extensions"] as? [String], ["klipboard@klipboard-beryl.vercel.app"])
        XCTAssertNil(firefox["allowed_origins"])
    }

    func testDisconnectRemovesOnlyOurFile() throws {
        try makeBrowserDir("Google/Chrome")

        let connector = BrowserConnector(home: tempHome, executable: executable)
        try connector.connect()

        let otherHost = manifestURL("Google/Chrome")
            .deletingLastPathComponent()
            .appendingPathComponent("com.example.other.json")
        try Data("{}".utf8).write(to: otherHost)

        connector.disconnect()

        XCTAssertFalse(FileManager.default.fileExists(atPath: manifestURL("Google/Chrome").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: otherHost.path))
    }

    func testSkipsTemporaryLocation() throws {
        try makeBrowserDir("Google/Chrome")

        let translocated = URL(
            fileURLWithPath: "/private/var/folders/xx/AppTranslocation/1234/d/Klipboard.app/Contents/MacOS/KlipboardHelper"
        )
        let connector = BrowserConnector(home: tempHome, executable: translocated)

        XCTAssertThrowsError(try connector.connect())
        XCTAssertFalse(FileManager.default.fileExists(atPath: manifestURL("Google/Chrome").path))
    }

    private var appSupport: URL {
        tempHome.appendingPathComponent("Library/Application Support", isDirectory: true)
    }

    private func makeBrowserDir(_ relativePath: String) throws {
        let dir = appSupport.appendingPathComponent(relativePath, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func manifestURL(_ browserWriteTo: String) -> URL {
        appSupport
            .appendingPathComponent(browserWriteTo, isDirectory: true)
            .appendingPathComponent("NativeMessagingHosts", isDirectory: true)
            .appendingPathComponent("com.abhishek.klipboard.json")
    }

    private func readJSON(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        let object = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(object as? [String: Any])
    }
}
