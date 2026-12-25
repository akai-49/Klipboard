import Foundation

enum AIApp: CaseIterable, Identifiable, Hashable {
    case claudeDesktop
    case claudeCode
    case chatGPT
    case antigravity
    case geminiCLI
    case gemini
    case cursor

    var id: Self { self }

    var title: String {
        switch self {
        case .claudeDesktop: return "Claude Desktop"
        case .claudeCode: return "Claude Code"
        case .chatGPT: return "Codex (in the ChatGPT app)"
        case .antigravity: return "Antigravity"
        case .geminiCLI: return "Gemini CLI"
        case .gemini: return "Gemini (Mac app)"
        case .cursor: return "Cursor"
        }
    }
}

/// Manages Klipboard's MCP server entry in supported AI apps' settings.
struct AIConnector {
    enum State: Equatable {
        case notFound
        case off
        case connected
        case moved
        case manual
    }

    enum ConnectError: Error, LocalizedError {
        case appTranslocated
        case invalidSettings
        case existingEntryConflict

        var errorDescription: String? {
            switch self {
            case .appTranslocated:
                return "Move Klipboard to Applications before connecting AI apps."
            case .invalidSettings:
                return "The settings file could not be read. Use Copy Steps to add Klipboard manually."
            case .existingEntryConflict:
                return "A different klipboard entry already exists in this app's settings."
            }
        }
    }

    private static let tomlStart = "# Klipboard start"
    private static let tomlEnd = "# Klipboard end"

    let home: URL
    let executable: URL
    let applications: URL

    init(
        home: URL,
        executable: URL,
        applications: URL = URL(fileURLWithPath: "/Applications")
    ) {
        self.home = home
        self.executable = executable
        self.applications = applications
    }

    func state(_ app: AIApp) -> State {
        guard isFound(app) else { return .notFound }

        switch app {
        case .claudeCode, .gemini, .antigravity:
            return .manual
        case .claudeDesktop, .cursor, .geminiCLI:
            return jsonState(at: settingsURL(for: app))
        case .chatGPT:
            return tomlState(at: settingsURL(for: app))
        }
    }

    func connect(_ app: AIApp) throws {
        // Gatekeeper runs unmoved downloads from a read-only randomized path.
        if executable.path.contains("/AppTranslocation/") {
            throw ConnectError.appTranslocated
        }

        switch app {
        case .claudeCode, .gemini, .antigravity:
            return
        case .claudeDesktop, .cursor, .geminiCLI:
            try connectJSON(at: settingsURL(for: app))
        case .chatGPT:
            try connectTOML(at: settingsURL(for: app))
        }
    }

    func disconnect(_ app: AIApp) throws {
        switch app {
        case .claudeCode, .gemini, .antigravity:
            return
        case .claudeDesktop, .cursor, .geminiCLI:
            try disconnectJSON(at: settingsURL(for: app))
        case .chatGPT:
            try disconnectTOML(at: settingsURL(for: app))
        }
    }

    func manualSteps(_ app: AIApp) -> String {
        switch app {
        case .claudeCode:
            return "claude mcp add --scope user klipboard -- \"\(executable.path)\" --mcp"
        case .antigravity:
            return "agy mcp add klipboard -- \"\(executable.path)\" --mcp"
        case .gemini:
            return """
            In Gemini, open Settings → Connected Apps → Custom → Local MCP and add:
            Name: klipboard
            Command: \(executable.path)
            Args: --mcp
            """
        case .claudeDesktop, .cursor, .geminiCLI:
            let path = settingsURL(for: app).path
            return """
            Add this to "mcpServers" in \(path):
            "klipboard": {
              "command": "\(executable.path)",
              "args": ["--mcp"]
            }
            """
        case .chatGPT:
            let path = settingsURL(for: app).path
            return """
            Add this to \(path):
            \(tomlBlock())
            """
        }
    }

    // MARK: - Discovery

    private func isFound(_ app: AIApp) -> Bool {
        var isDir: ObjCBool = false
        if app == .geminiCLI {
            let file = settingsURL(for: .geminiCLI)
            return FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir) && !isDir.boolValue
        }

        let folder: URL
        switch app {
        case .claudeDesktop:
            folder = home.appendingPathComponent("Library/Application Support/Claude", isDirectory: true)
        case .cursor:
            folder = home.appendingPathComponent(".cursor", isDirectory: true)
        case .geminiCLI:
            return false
        case .antigravity:
            folder = home.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
        case .chatGPT:
            folder = home.appendingPathComponent(".codex", isDirectory: true)
        case .claudeCode:
            folder = home.appendingPathComponent(".claude", isDirectory: true)
        case .gemini:
            folder = applications.appendingPathComponent("Gemini.app", isDirectory: true)
        }
        return FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir) && isDir.boolValue
    }

    private func settingsURL(for app: AIApp) -> URL {
        switch app {
        case .claudeDesktop:
            return home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
        case .cursor:
            return home.appendingPathComponent(".cursor/mcp.json")
        case .geminiCLI:
            return home.appendingPathComponent(".gemini/settings.json")
        case .antigravity:
            return home.appendingPathComponent(".gemini/antigravity-cli")
        case .chatGPT:
            return home.appendingPathComponent(".codex/config.toml")
        case .claudeCode:
            return home.appendingPathComponent(".claude")
        case .gemini:
            return applications.appendingPathComponent("Gemini.app")
        }
    }

    private func isKlipboardCommand(_ command: String) -> Bool {
        command == executable.path || command.hasSuffix("/Klipboard.app/Contents/MacOS/Klipboard")
    }

    private func commandState(_ command: String) -> State {
        if command == executable.path { return .connected }
        if command.hasSuffix("/Klipboard.app/Contents/MacOS/Klipboard") { return .moved }
        return .off
    }

    // MARK: - JSON

    private func jsonState(at fileURL: URL) -> State {
        let targetURL = fileURL.resolvingSymlinksInPath()
        guard let data = try? Data(contentsOf: targetURL),
              !isBlankData(data),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let servers = root["mcpServers"] as? [String: Any],
              let entry = servers["klipboard"] as? [String: Any],
              let command = entry["command"] as? String else {
            return .off
        }
        return commandState(command)
    }

    private func connectJSON(at fileURL: URL) throws {
        let fm = FileManager.default
        let targetURL = fileURL.resolvingSymlinksInPath()
        let oldData = fm.fileExists(atPath: targetURL.path) ? try Data(contentsOf: targetURL) : nil

        var root = try parseJSONRoot(oldData)
        var servers = try parseMCPServers(from: root)

        if let existing = servers["klipboard"] {
            guard let entry = existing as? [String: Any],
                  let command = entry["command"] as? String,
                  isKlipboardCommand(command) else {
                throw ConnectError.existingEntryConflict
            }
        }

        servers["klipboard"] = [
            "command": executable.path,
            "args": ["--mcp"],
        ]
        root["mcpServers"] = servers

        let newData = try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )

        if let oldData {
            try writeBackup(oldData, beside: fileURL)
        }
        try writeAtomically(newData, to: targetURL)
    }

    private func disconnectJSON(at fileURL: URL) throws {
        let fm = FileManager.default
        let targetURL = fileURL.resolvingSymlinksInPath()
        guard fm.fileExists(atPath: targetURL.path) else { return }

        let oldData = try Data(contentsOf: targetURL)
        if isBlankData(oldData) { return }

        var root = try parseJSONRoot(oldData)
        guard root["mcpServers"] != nil else { return }
        var servers = try parseMCPServers(from: root)

        guard let existing = servers["klipboard"] else { return }
        guard let entry = existing as? [String: Any],
              let command = entry["command"] as? String,
              isKlipboardCommand(command) else {
            throw ConnectError.existingEntryConflict
        }

        servers.removeValue(forKey: "klipboard")
        root["mcpServers"] = servers

        let newData = try JSONSerialization.data(
            withJSONObject: root,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )

        try writeBackup(oldData, beside: fileURL)
        try writeAtomically(newData, to: targetURL)
    }

    private func isBlankData(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8) else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func parseJSONRoot(_ data: Data?) throws -> [String: Any] {
        guard let data, !isBlankData(data) else { return [:] }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw ConnectError.invalidSettings
        }
        guard let dict = object as? [String: Any] else {
            throw ConnectError.invalidSettings
        }
        return dict
    }

    private func parseMCPServers(from root: [String: Any]) throws -> [String: Any] {
        guard let raw = root["mcpServers"] else { return [:] }
        guard let dict = raw as? [String: Any] else {
            throw ConnectError.invalidSettings
        }
        return dict
    }

    // MARK: - TOML

    private func tomlState(at fileURL: URL) -> State {
        let targetURL = fileURL.resolvingSymlinksInPath()
        guard let data = try? Data(contentsOf: targetURL),
              let text = String(data: data, encoding: .utf8),
              let blockRange = try? findTOMLBlock(in: text) else {
            return .off
        }
        let block = String(text[blockRange])
        guard let command = extractTOMLCommand(from: block) else { return .off }
        return commandState(command)
    }

    private func connectTOML(at fileURL: URL) throws {
        let fm = FileManager.default
        let targetURL = fileURL.resolvingSymlinksInPath()
        let oldData = fm.fileExists(atPath: targetURL.path) ? try Data(contentsOf: targetURL) : nil
        let text: String
        if let oldData {
            guard let decoded = String(data: oldData, encoding: .utf8) else {
                throw ConnectError.invalidSettings
            }
            text = decoded
        } else {
            text = ""
        }

        let blockRange = try findTOMLBlock(in: text)
        if hasExternalKlipboardSection(in: text, excluding: blockRange) {
            throw ConnectError.existingEntryConflict
        }

        let block = tomlBlock()
        let newText: String
        if let blockRange {
            var updated = text
            updated.replaceSubrange(blockRange, with: block)
            newText = updated
        } else if text.isEmpty {
            newText = block + "\n"
        } else if text.hasSuffix("\n") {
            newText = text + block + "\n"
        } else {
            newText = text + "\n" + block + "\n"
        }

        if let oldData {
            try writeBackup(oldData, beside: fileURL)
        }
        try writeAtomically(Data(newText.utf8), to: targetURL)
    }

    private func disconnectTOML(at fileURL: URL) throws {
        let fm = FileManager.default
        let targetURL = fileURL.resolvingSymlinksInPath()
        guard fm.fileExists(atPath: targetURL.path) else { return }

        let oldData = try Data(contentsOf: targetURL)
        guard let text = String(data: oldData, encoding: .utf8) else {
            throw ConnectError.invalidSettings
        }
        guard let blockRange = try findTOMLBlock(in: text) else { return }
        if hasExternalKlipboardSection(in: text, excluding: blockRange) {
            throw ConnectError.existingEntryConflict
        }

        var end = blockRange.upperBound
        if end < text.endIndex {
            if text[end] == "\r" {
                end = text.index(after: end)
                if end < text.endIndex && text[end] == "\n" {
                    end = text.index(after: end)
                }
            } else if text[end] == "\n" {
                end = text.index(after: end)
            }
        }

        var updated = text
        updated.removeSubrange(blockRange.lowerBound..<end)

        try writeBackup(oldData, beside: fileURL)
        try writeAtomically(Data(updated.utf8), to: targetURL)
    }

    private func findTOMLBlock(in text: String) throws -> Range<String.Index>? {
        let startRange = text.range(of: Self.tomlStart)
        let endRange = text.range(of: Self.tomlEnd)

        switch (startRange, endRange) {
        case (nil, nil):
            return nil
        case (let start?, let end?) where start.lowerBound <= end.lowerBound:
            return start.lowerBound..<end.upperBound
        default:
            throw ConnectError.invalidSettings
        }
    }

    private func hasExternalKlipboardSection(in text: String, excluding blockRange: Range<String.Index>?) -> Bool {
        let outside: String
        if let blockRange {
            outside = String(text[..<blockRange.lowerBound]) + String(text[blockRange.upperBound...])
        } else {
            outside = text
        }

        let patterns = [
            #"^\s*\[\s*["']?mcp_servers["']?\s*\.\s*["']?klipboard["']?\s*(\]|\.)"#,
            #"^\s*["']?mcp_servers["']?\s*=\s*\{"#,
            #"^\s*["']?mcp_servers["']?\s*\.\s*["']?klipboard["']?\s*(\.|=)"#,
            #"^\s*["']?klipboard["']?\s*(\.|=)"#,
        ]
        let regexes = patterns.compactMap { try? NSRegularExpression(pattern: $0) }

        for line in outside.components(separatedBy: .newlines) {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if regexes.contains(where: { $0.firstMatch(in: line, range: range) != nil }) {
                return true
            }
        }
        return false
    }

    private func tomlBlock() -> String {
        """
        \(Self.tomlStart)
        [mcp_servers.klipboard]
        command = \(tomlBasicString(executable.path))
        args = ["--mcp"]
        \(Self.tomlEnd)
        """
    }

    private func tomlBasicString(_ value: String) -> String {
        var result = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": result += "\\\\"
            case "\"": result += "\\\""
            case "\u{08}": result += "\\b"
            case "\u{09}": result += "\\t"
            case "\u{0A}": result += "\\n"
            case "\u{0C}": result += "\\f"
            case "\u{0D}": result += "\\r"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    result += String(format: "\\u%04X", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        result += "\""
        return result
    }

    private func extractTOMLCommand(from block: String) -> String? {
        for rawLine in block.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("command") else { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let rhs = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard rhs.hasPrefix("\""), rhs.hasSuffix("\""), rhs.count >= 2 else { continue }
            let inner = String(rhs.dropFirst().dropLast())
            return unescapeTOMLBasicString(inner)
        }
        return nil
    }

    private func unescapeTOMLBasicString(_ value: String) -> String {
        var result = ""
        var i = value.startIndex
        while i < value.endIndex {
            let ch = value[i]
            if ch == "\\" {
                let next = value.index(after: i)
                guard next < value.endIndex else {
                    result.append(ch)
                    break
                }
                switch value[next] {
                case "\\": result.append("\\")
                case "\"": result.append("\"")
                case "b": result.append("\u{08}")
                case "t": result.append("\t")
                case "n": result.append("\n")
                case "f": result.append("\u{0C}")
                case "r": result.append("\r")
                case "u":
                    let hexStart = value.index(after: next)
                    if let hexEnd = value.index(hexStart, offsetBy: 4, limitedBy: value.endIndex),
                       let code = UInt32(value[hexStart..<hexEnd], radix: 16),
                       let scalar = UnicodeScalar(code) {
                        result.unicodeScalars.append(scalar)
                        i = hexEnd
                        continue
                    }
                    result.append("u")
                default:
                    result.append(value[next])
                }
                i = value.index(after: next)
            } else {
                result.append(ch)
                i = value.index(after: i)
            }
        }
        return result
    }

    // MARK: - File I/O

    /// Settings can hold passwords, so the copy gets the same permissions before it has any content.
    private func writeBackup(_ data: Data, beside fileURL: URL) throws {
        let fm = FileManager.default
        let backupPath = fileURL.path + ".klipboard-backup"
        let source = fileURL.resolvingSymlinksInPath().path
        let permissions = try fm.attributesOfItem(atPath: source)[.posixPermissions] ?? 0o600
        try? fm.removeItem(atPath: backupPath)
        guard fm.createFile(atPath: backupPath, contents: nil, attributes: [.posixPermissions: permissions]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: backupPath))
        defer { try? handle.close() }
        try handle.write(contentsOf: data)
    }

    private func writeAtomically(_ data: Data, to targetURL: URL) throws {
        let fm = FileManager.default
        let permissions = (try? fm.attributesOfItem(atPath: targetURL.path))?[.posixPermissions]
        try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: targetURL, options: .atomic)
        if let permissions {
            try? fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: targetURL.path)
        }
    }
}
