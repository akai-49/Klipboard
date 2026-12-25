import Foundation

/// Registers and removes Klipboard's native messaging host manifest for installed browsers.
struct BrowserConnector {
    static let hostName = "com.abhishek.klipboard"
    static let firefoxID = "klipboard@klipboard-beryl.vercel.app"
    static let chromeIDs = ["jnhbgichneddoljobiokljmmjbdphagh"]

    enum ConnectError: Error, LocalizedError {
        case appTranslocated

        var errorDescription: String? {
            switch self {
            case .appTranslocated:
                return "Move Klipboard to Applications before connecting browsers."
            }
        }
    }

    private struct Browser {
        let name: String
        let foundBy: String
        let writeTo: String
        let isFirefox: Bool
    }

    private struct Manifest: Encodable {
        let name: String
        let description: String
        let path: String
        let type: String
        let allowed_origins: [String]?
        let allowed_extensions: [String]?
    }

    private static let browsers: [Browser] = [
        Browser(name: "Chrome", foundBy: "Google/Chrome", writeTo: "Google/Chrome", isFirefox: false),
        Browser(name: "Brave", foundBy: "BraveSoftware/Brave-Browser", writeTo: "BraveSoftware/Brave-Browser", isFirefox: false),
        Browser(name: "Edge", foundBy: "Microsoft Edge", writeTo: "Microsoft Edge", isFirefox: false),
        Browser(name: "Vivaldi", foundBy: "Vivaldi", writeTo: "Vivaldi", isFirefox: false),
        Browser(name: "Arc", foundBy: "Arc/User Data", writeTo: "Arc/User Data", isFirefox: false),
        Browser(name: "Firefox", foundBy: "Firefox", writeTo: "Mozilla", isFirefox: true),
    ]

    let home: URL
    let executable: URL

    init(home: URL, executable: URL) {
        self.home = home
        self.executable = executable
    }

    var installed: [String] {
        installedBrowsers.map(\.name)
    }

    func connect() throws {
        // Gatekeeper runs unmoved downloads from a read-only randomized path.
        if executable.path.contains("/AppTranslocation/") {
            throw ConnectError.appTranslocated
        }

        let fm = FileManager.default
        for browser in installedBrowsers {
            let fileURL = manifestURL(for: browser)
            let data = try manifestData(for: browser)
            if let existing = try? Data(contentsOf: fileURL), existing == data {
                continue
            }
            try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        }
    }

    func disconnect() {
        let fm = FileManager.default
        for browser in Self.browsers {
            try? fm.removeItem(at: manifestURL(for: browser))
        }
    }

    private var appSupport: URL {
        home.appendingPathComponent("Library/Application Support", isDirectory: true)
    }

    private var installedBrowsers: [Browser] {
        let fm = FileManager.default
        return Self.browsers.filter { browser in
            var isDir: ObjCBool = false
            let dir = appSupport.appendingPathComponent(browser.foundBy, isDirectory: true)
            return fm.fileExists(atPath: dir.path, isDirectory: &isDir) && isDir.boolValue
        }
    }

    private func manifestURL(for browser: Browser) -> URL {
        appSupport
            .appendingPathComponent(browser.writeTo, isDirectory: true)
            .appendingPathComponent("NativeMessagingHosts", isDirectory: true)
            .appendingPathComponent("\(Self.hostName).json")
    }

    private func manifestData(for browser: Browser) throws -> Data {
        let origins = browser.isFirefox ? nil : Self.chromeIDs.map { "chrome-extension://\($0)/" }
        let extensions = browser.isFirefox ? [Self.firefoxID] : nil
        let manifest = Manifest(
            name: Self.hostName,
            description: "Klipboard browser notes helper",
            path: executable.path,
            type: "stdio",
            allowed_origins: origins,
            allowed_extensions: extensions
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(manifest)
    }
}
