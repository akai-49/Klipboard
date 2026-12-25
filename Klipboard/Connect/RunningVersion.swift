import Foundation

/// Notices when the app is replaced while a helper is running, and continues as the new version.
/// AI apps keep a helper for days; without this, privacy fixes would not reach it.
struct RunningVersion {
    let path: String
    private let file: FileID?

    private struct FileID: Equatable {
        let device: dev_t
        let inode: ino_t
        let modified: Int
    }

    init(path: String) {
        self.path = path
        file = Self.fileID(path)
    }

    /// True as well while the app is missing, such as in the middle of an update.
    var isReplaced: Bool { Self.fileID(path) != file }

    /// Starts the new version in this same process, so the AI app keeps its connection.
    /// Returns only if that is not possible.
    func restart(_ arguments: [String] = CommandLine.arguments) {
        for _ in 0..<20 where !FileManager.default.isExecutableFile(atPath: path) {
            usleep(250_000)
        }
        var argv = ([path] + arguments.dropFirst()).map { strdup($0) }
        argv.append(nil)
        execv(path, argv)
        argv.forEach { free($0) }
    }

    private static func fileID(_ path: String) -> FileID? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return FileID(device: info.st_dev, inode: info.st_ino, modified: info.st_mtimespec.tv_sec)
    }
}
