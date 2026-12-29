import AppKit
import Foundation

/// Answers Chrome and Firefox Native Messaging requests over stdin/stdout and exits.
final class BrowserHost {
    private static let maxMessageBytes = 1_048_576
    private static let maxListNotes = 20
    private static let maxNoteTextLength = 500

    private let inbox: NoteInbox
    private let reader: HistoryReader
    private let isAppRunning: () -> Bool
    private let isEnabled: () -> Bool

    init(
        inbox: NoteInbox,
        reader: HistoryReader,
        isAppRunning: @escaping () -> Bool = BrowserHost.isMainAppRunning,
        isEnabled: @escaping () -> Bool = { Prefs.browserNotes }
    ) {
        self.inbox = inbox
        self.reader = reader
        self.isAppRunning = isAppRunning
        self.isEnabled = isEnabled
    }

    static func isBrowserLaunch(_ arguments: [String]) -> Bool {
        arguments.dropFirst().contains { arg in
            arg.hasPrefix("chrome-extension://") || arg == BrowserConnector.firefoxID
        }
    }

    /// Reads one framed message, writes the framed reply, and returns true when launched by a browser.
    static func runAsHelper(_ arguments: [String] = CommandLine.arguments) -> Bool {
        guard isBrowserLaunch(arguments) else { return false }
        let host = BrowserHost(inbox: NoteInbox(), reader: HistoryReader())
        if let message = readMessage(from: FileHandle.standardInput) {
            let response = host.reply(to: message)
            try? FileHandle.standardOutput.write(contentsOf: frame(response))
        }
        return true
    }

    static func frame(_ json: Data) -> Data {
        var length = UInt32(json.count).littleEndian
        var framed = Data(bytes: &length, count: 4)
        framed.append(json)
        return framed
    }

    static func readMessage(from handle: FileHandle) -> Data? {
        guard let header = readExactly(4, from: handle) else { return nil }
        let rawLength = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        let length = Int(UInt32(littleEndian: rawLength))
        guard length > 0, length <= maxMessageBytes else { return nil }
        return readExactly(length, from: handle)
    }

    func reply(to message: Data) -> Data {
        guard let request = try? JSONDecoder().decode(Request.self, from: message) else {
            return encode(ErrorReply(error: "Invalid request."))
        }

        switch request.type {
        case "ping":
            return encode(PingReply(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
        case "save":
            return handleSave(request)
        case "list":
            return handleList(request)
        default:
            return encode(ErrorReply(error: "Unknown request type."))
        }
    }

    private func handleSave(_ request: Request) -> Data {
        guard isEnabled() else {
            return encode(ErrorReply(error: "Browser notes are off. Open Klipboard, go to Settings → Connect and turn on browser notes."))
        }
        var savedNote = SavedNote(
            text: request.text ?? "",
            note: request.note,
            pageURL: request.url ?? "",
            pageTitle: request.title,
            browser: request.browser
        )
        // Notes the extension kept until Klipboard was installed.
        if let savedAt = request.savedAt {
            savedNote.createdAt = Date(timeIntervalSince1970: savedAt / 1000)
        }
        guard savedNote.item != nil else {
            return encode(ErrorReply(error: "Only http and https pages with text or a title can be saved."))
        }
        do {
            try inbox.add(savedNote)
        } catch {
            return encode(ErrorReply(error: "Could not save note."))
        }
        return encode(SaveReply(running: isAppRunning()))
    }

    private func handleList(_ request: Request) -> Data {
        guard isEnabled() else {
            return encode(ErrorReply(error: "Browser notes are off. Open Klipboard, go to Settings → Connect and turn on browser notes."))
        }
        guard let url = request.url,
              let matchingNotes = reader.notes(onPage: url) else {
            return encode(ErrorReply(error: "Only http and https pages are supported."))
        }
        let notes = matchingNotes
            .prefix(Self.maxListNotes)
            .map { item in
                NoteSummary(
                    text: String((item.text ?? "").prefix(Self.maxNoteTextLength)),
                    note: item.note.map { String($0.prefix(Self.maxNoteTextLength)) },
                    date: item.createdAt
                )
            }
        return encode(ListReply(notes: notes))
    }

    private static func isMainAppRunning() -> Bool {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.abhishek.Klipboard"
        let myPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .contains { $0.processIdentifier != myPID }
    }

    private static func readExactly(_ count: Int, from handle: FileHandle) -> Data? {
        var buffer = Data()
        buffer.reserveCapacity(count)
        while buffer.count < count {
            guard let chunk = try? handle.read(upToCount: count - buffer.count), !chunk.isEmpty else {
                return nil
            }
            buffer.append(chunk)
        }
        return buffer
    }

    private func encode<T: Encodable>(_ value: T) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(value)) ?? Data("{\"ok\":false,\"error\":\"Encoding failed.\"}".utf8)
    }

    private struct Request: Decodable {
        let type: String
        let text: String?
        let note: String?
        let url: String?
        let title: String?
        let browser: String?
        let savedAt: Double?
    }

    private struct PingReply: Encodable {
        let ok = true
        let version: String
    }

    private struct SaveReply: Encodable {
        let ok = true
        let running: Bool
    }

    private struct ListReply: Encodable {
        let ok = true
        let notes: [NoteSummary]
    }

    private struct NoteSummary: Encodable {
        let text: String
        let note: String?
        let date: Date
    }

    private struct ErrorReply: Encodable {
        let ok = false
        let error: String
    }
}
