import Foundation

/// Loads saved JSON. A file that can't be read is moved aside, so the next save can't overwrite it.
enum SafeJSON {
    static func load<T: Decodable>(_ type: T.Type, from url: URL) -> (value: T?, damagedFile: URL?) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (nil, nil) }
        if let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(type, from: data) {
            return (value, nil)
        }
        let damaged = url.deletingLastPathComponent().appendingPathComponent(damagedName(for: url))
        do {
            try FileManager.default.moveItem(at: url, to: damaged)
            return (nil, damaged)
        } catch {
            NSLog("Klipboard: could not move damaged \(url.lastPathComponent): \(error)")
            return (nil, url)
        }
    }

    /// Whether an earlier version of `url` was moved aside and is still there.
    static func hasDamagedCopy(of url: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)) ?? []
        return names.contains { $0.hasPrefix(damagedPrefix(for: url)) }
    }

    private static func damagedPrefix(for url: URL) -> String {
        "\(url.deletingPathExtension().lastPathComponent).damaged-"
    }

    private static func damagedName(for url: URL) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss-SSS"
        return "\(damagedPrefix(for: url))\(formatter.string(from: Date())).json"
    }
}
