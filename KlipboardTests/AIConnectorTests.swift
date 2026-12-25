import XCTest
@testable import Klipboard

final class AIConnectorTests: XCTestCase {
    private var tempHome: URL!
    private var tempApps: URL!
    private var executable: URL!

    override func setUpWithError() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        tempHome = base.appendingPathComponent("home", isDirectory: true)
        tempApps = base.appendingPathComponent("apps", isDirectory: true)
        try FileManager.default.createDirectory(at: tempHome, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tempApps, withIntermediateDirectories: true)
        executable = base.appendingPathComponent("Klipboard.app/Contents/MacOS/Klipboard")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempHome.deletingLastPathComponent())
    }

    func testKeepsOtherServersAndSettings() throws {
        let fileURL = try makeClaudeDesktopConfig("""
        {
          "theme": "dark",
          "mcpServers": {
            "other": {
              "command": "/usr/local/bin/other",
              "args": ["--serve"]
            }
          }
        }
        """)

        let connector = makeConnector()
        XCTAssertEqual(connector.state(.claudeDesktop), .off)

        try connector.connect(.claudeDesktop)
        XCTAssertEqual(connector.state(.claudeDesktop), .connected)

        let afterConnect = try readJSON(at: fileURL)
        XCTAssertEqual(afterConnect["theme"] as? String, "dark")
        let serversAfterConnect = try XCTUnwrap(afterConnect["mcpServers"] as? [String: Any])
        XCTAssertNotNil(serversAfterConnect["other"])
        let klipboard = try XCTUnwrap(serversAfterConnect["klipboard"] as? [String: Any])
        XCTAssertEqual(klipboard["command"] as? String, executable.path)
        XCTAssertEqual(klipboard["args"] as? [String], ["--mcp"])

        try connector.disconnect(.claudeDesktop)
        XCTAssertEqual(connector.state(.claudeDesktop), .off)

        let afterDisconnect = try readJSON(at: fileURL)
        XCTAssertEqual(afterDisconnect["theme"] as? String, "dark")
        let serversAfterDisconnect = try XCTUnwrap(afterDisconnect["mcpServers"] as? [String: Any])
        XCTAssertNotNil(serversAfterDisconnect["other"])
        XCTAssertNil(serversAfterDisconnect["klipboard"])
    }

    func testUnreadableSettingsAreNotTouched() throws {
        let raw = """
        {
          // user comment
          "mcpServers": {}
        }
        """
        let fileURL = try makeClaudeDesktopConfig(raw)
        let originalBytes = Data(raw.utf8)

        let connector = makeConnector()
        XCTAssertThrowsError(try connector.connect(.claudeDesktop))
        XCTAssertEqual(try Data(contentsOf: fileURL), originalBytes)
    }

    func testMakesABackupFirst() throws {
        let raw = "{\"theme\":\"light\"}\n"
        let fileURL = try makeClaudeDesktopConfig(raw)
        let backupURL = URL(fileURLWithPath: fileURL.path + ".klipboard-backup")

        try makeConnector().connect(.claudeDesktop)

        XCTAssertEqual(try Data(contentsOf: backupURL), Data(raw.utf8))
    }

    func testBackupStaysPrivate() throws {
        let fileURL = try makeClaudeDesktopConfig("{\"token\":\"secret\"}")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)

        // Twice: the second backup replaces the first.
        for _ in 0..<2 {
            try makeConnector().connect(.claudeDesktop)
            for path in [fileURL.path, fileURL.path + ".klipboard-backup"] {
                XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int, 0o600)
            }
        }
    }

    func testKeepsLinkedSettingsFile() throws {
        let dir = tempHome.appendingPathComponent(".cursor", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let realFile = tempHome.appendingPathComponent("real-mcp.json")
        try Data("{\"mcpServers\":{}}".utf8).write(to: realFile)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: realFile.path)

        let linkURL = dir.appendingPathComponent("mcp.json")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: realFile)

        try makeConnector().connect(.cursor)

        let resourceValues = try linkURL.resourceValues(forKeys: [.isSymbolicLinkKey])
        XCTAssertEqual(resourceValues.isSymbolicLink, true)

        let updated = try readJSON(at: realFile)
        let servers = try XCTUnwrap(updated["mcpServers"] as? [String: Any])
        XCTAssertNotNil(servers["klipboard"])

        let attrs = try FileManager.default.attributesOfItem(atPath: realFile.path)
        XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
    }

    func testTomlAddsAndRemovesOnlyOurBlock() throws {
        let codexDir = tempHome.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let tomlURL = codexDir.appendingPathComponent("config.toml")
        let original = "model = \"gpt-5\"\n\n[mcp_servers.other]\ncommand = \"other\"\n"
        try Data(original.utf8).write(to: tomlURL)

        let connector = makeConnector()
        try connector.connect(.chatGPT)
        XCTAssertEqual(connector.state(.chatGPT), .connected)

        // Connecting twice should keep only one Klipboard block.
        try connector.connect(.chatGPT)
        let connectedText = try String(contentsOf: tomlURL, encoding: .utf8)
        XCTAssertEqual(connectedText.components(separatedBy: "# Klipboard start").count - 1, 1)
        XCTAssertTrue(connectedText.hasPrefix(original))

        try connector.disconnect(.chatGPT)
        XCTAssertEqual(connector.state(.chatGPT), .off)
        XCTAssertEqual(try String(contentsOf: tomlURL, encoding: .utf8), original)
    }

    func testTomlWithSomeoneElsesEntryIsRefused() throws {
        let codexDir = tempHome.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let tomlURL = codexDir.appendingPathComponent("config.toml")
        let original = "[mcp_servers.\"klipboard\"]\ncommand = \"/usr/local/bin/other\"\n"
        try Data(original.utf8).write(to: tomlURL)

        XCTAssertThrowsError(try makeConnector().connect(.chatGPT))
        XCTAssertEqual(try String(contentsOf: tomlURL, encoding: .utf8), original)
    }

    func testTomlInlineServersAreRefused() throws {
        let codexDir = tempHome.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let tomlURL = codexDir.appendingPathComponent("config.toml")

        let cases = [
            "mcp_servers = { other = { command = \"other\" } }\n",
            "mcp_servers.klipboard.command = \"/usr/local/bin/other\"\n",
            "[mcp_servers]\nklipboard = { command = \"/usr/local/bin/other\" }\n",
            "[mcp_servers]\nklipboard.command = \"/usr/local/bin/other\"\n",
        ]

        for original in cases {
            try Data(original.utf8).write(to: tomlURL)
            XCTAssertThrowsError(try makeConnector().connect(.chatGPT)) { error in
                XCTAssertEqual(error as? AIConnector.ConnectError, .existingEntryConflict)
            }
            XCTAssertEqual(try String(contentsOf: tomlURL, encoding: .utf8), original)
        }
    }

    func testTomlDisconnectKeepsAppAdditions() throws {
        let codexDir = tempHome.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let tomlURL = codexDir.appendingPathComponent("config.toml")

        let connector = makeConnector()
        try connector.connect(.chatGPT)
        let connected = try String(contentsOf: tomlURL, encoding: .utf8)
        let withAdditions = connected + "\n[mcp_servers.klipboard.tools.search_notes]\napproval_mode = \"approve\"\n"
        try Data(withAdditions.utf8).write(to: tomlURL)

        XCTAssertThrowsError(try connector.disconnect(.chatGPT)) { error in
            XCTAssertEqual(error as? AIConnector.ConnectError, .existingEntryConflict)
        }
        XCTAssertEqual(try String(contentsOf: tomlURL, encoding: .utf8), withAdditions)
    }

    func testMovedAppNeedsReconnect() throws {
        let oldPath = "/Volumes/Old/Klipboard.app/Contents/MacOS/Klipboard"
        _ = try makeClaudeDesktopConfig("""
        {
          "mcpServers": {
            "klipboard": {
              "command": "\(oldPath)",
              "args": ["--mcp"]
            }
          }
        }
        """)

        let connector = makeConnector()
        XCTAssertEqual(connector.state(.claudeDesktop), .moved)

        try connector.connect(.claudeDesktop)
        XCTAssertEqual(connector.state(.claudeDesktop), .connected)
    }

    func testManualAppsAndAppTranslocation() throws {
        try FileManager.default.createDirectory(
            at: tempHome.appendingPathComponent(".claude", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: tempApps.appendingPathComponent("Gemini.app", isDirectory: true),
            withIntermediateDirectories: true
        )
        _ = try makeClaudeDesktopConfig("{}")

        let connector = makeConnector()
        XCTAssertEqual(connector.state(.claudeCode), .manual)
        XCTAssertEqual(connector.state(.gemini), .manual)
        XCTAssertTrue(connector.manualSteps(.claudeCode).contains(executable.path))
        XCTAssertTrue(connector.manualSteps(.gemini).contains(executable.path))

        let translocated = AIConnector(
            home: tempHome,
            executable: URL(fileURLWithPath: "/private/var/folders/xx/AppTranslocation/123/d/Klipboard.app/Contents/MacOS/Klipboard"),
            applications: tempApps
        )
        XCTAssertThrowsError(try translocated.connect(.claudeDesktop))
    }

    func testAntigravityAndGeminiCLIAreToldApart() throws {
        let antigravityDir = tempHome.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
        try FileManager.default.createDirectory(at: antigravityDir, withIntermediateDirectories: true)

        let connector = makeConnector()
        XCTAssertEqual(connector.state(.antigravity), .manual)
        XCTAssertEqual(connector.state(.geminiCLI), .notFound)
        XCTAssertEqual(
            connector.manualSteps(.antigravity),
            "agy mcp add klipboard -- \"\(executable.path)\" --mcp"
        )

        let geminiSettings = tempHome.appendingPathComponent(".gemini/settings.json")
        try Data("{}".utf8).write(to: geminiSettings)

        XCTAssertEqual(connector.state(.antigravity), .manual)
        XCTAssertEqual(connector.state(.geminiCLI), .off)
    }

    private func makeConnector() -> AIConnector {
        AIConnector(home: tempHome, executable: executable, applications: tempApps)
    }

    private func makeClaudeDesktopConfig(_ content: String) throws -> URL {
        let dir = tempHome.appendingPathComponent("Library/Application Support/Claude", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fileURL = dir.appendingPathComponent("claude_desktop_config.json")
        try Data(content.utf8).write(to: fileURL)
        return fileURL
    }

    private func readJSON(at url: URL) throws -> [String: Any] {
        let data = try Data(contentsOf: url)
        let obj = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(obj as? [String: Any])
    }
}
