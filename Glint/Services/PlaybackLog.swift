import Foundation

/// A tiny append-only log for the one thing that must never go wrong.
///
/// If the desktop ever freezes again, this file says what the feed was doing at
/// the moment the picture stopped: which reading it was using, how many passes it
/// had made, and why it gave up.
///
/// Lines are written synchronously, on the calling thread. An asynchronous log
/// loses exactly the lines that matter — the ones written by a feed that is torn
/// down a moment later.
enum PlaybackLog {
    static let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("Glint/logs/playback.log")
    }()

    private static let lock = NSLock()
    private static let limit = 512 * 1024

    static func note(_ message: String) {
        let stamp = Date.now.formatted(.iso8601)
        guard let data = "\(stamp) \(message)\n".data(using: .utf8) else { return }

        lock.lock()
        defer { lock.unlock() }

        let folder = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        if let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL)
        }
        trimIfNeeded()
    }

    /// Keeps the newest half of a log that has grown too large.
    private static func trimIfNeeded() {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attributes[.size] as? Int,
              size > limit,
              let data = try? Data(contentsOf: fileURL) else { return }
        let keep = data.suffix(limit / 2)
        try? Data(keep).write(to: fileURL)
    }
}
