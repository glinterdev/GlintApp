import Foundation

enum YouTubeImportError: LocalizedError {
    case toolMissing
    case invalidLink
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .toolMissing:
            return "yt-dlp is not installed. Run “brew install yt-dlp” in Terminal, then try again."
        case .invalidLink:
            return "That does not look like a YouTube link."
        case .cancelled:
            return "Download cancelled."
        case .failed(let message):
            return message.isEmpty ? "yt-dlp could not download this link." : message
        }
    }
}

/// Downloads a YouTube video with `yt-dlp`, into a temporary folder. Glint then
/// treats the file exactly like a dragged-in video: it is optimised once and
/// played through the same hardware path.
///
/// Only content the user has the right to use should be downloaded.
final class YouTubeImporter {
    private static let searchPaths = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
        "/opt/local/bin"
    ]

    private let lock = NSLock()
    private var runningProcess: Process?

    static func tool(named name: String) -> URL? {
        var candidates = searchPaths.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            candidates += path.split(separator: ":").map {
                URL(fileURLWithPath: String($0)).appendingPathComponent(name)
            }
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static var ytDlp: URL? { tool(named: "yt-dlp") }
    static var ffmpeg: URL? { tool(named: "ffmpeg") }
    static var isAvailable: Bool { ytDlp != nil }
    static var installHint: String { "brew install yt-dlp" }

    /// The format Glint asks for.
    ///
    /// A wallpaper is muted, so there is no need to fetch or merge an audio track:
    /// a video-only stream is downloaded exactly as YouTube serves it, which is
    /// what makes 1440p and 4K possible without ffmpeg.
    ///
    /// VP9 is excluded on purpose — macOS can open the mp4 container but has no
    /// VP9 decoder, and YouTube only ships VP9 inside WebM. Up to 1080p Glint asks
    /// for H.264 first (SDR, hardware decoded, always playable); above that it asks
    /// for YouTube's AV1 streams in mp4, which AVFoundation does decode.
    static func formatString(maxHeight: Int?) -> String {
        let cap = maxHeight.map { "[height<=\($0)]" } ?? ""
        if let maxHeight, maxHeight <= 1080 {
            return "bv*\(cap)[ext=mp4][vcodec^=avc1]/bv*\(cap)[ext=mp4][vcodec!*=vp]/b\(cap)[ext=mp4]/b\(cap)/b"
        }
        return "bv*\(cap)[ext=mp4][vcodec!*=vp]/b\(cap)[ext=mp4]/b\(cap)/b"
    }

    static func normalizedLink(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.contains("youtu.be/") || trimmed.contains("youtube.com") {
            return trimmed
        }
        if trimmed.count == 11, trimmed.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) {
            return "https://www.youtube.com/watch?v=\(trimmed)"
        }
        if let url = URL(string: trimmed), let host = url.host, host.contains("youtu") {
            return trimmed
        }
        return nil
    }

    /// Runs yt-dlp and returns the downloaded movie. Output files are named
    /// after the video's title, so the library gets a readable name for free.
    func download(link: String,
                  into directory: URL,
                  maxHeight: Int?,
                  progress: @escaping (Double) -> Void) async throws -> URL {
        guard let tool = Self.ytDlp else { throw YouTubeImportError.toolMissing }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = tool
        var arguments: [String] = []
        if let ffmpeg = Self.ffmpeg {
            arguments += ["--ffmpeg-location", ffmpeg.deletingLastPathComponent().path]
            arguments += ["--merge-output-format", "mp4"]
        }
        arguments += [
            "--no-playlist",
            "--newline",
            "--no-warnings",
            "--no-part",
            "--restrict-filenames",
            "--newline",
            "-f", Self.formatString(maxHeight: maxHeight),
            "-o", directory.appendingPathComponent("%(title)s.%(ext)s").path,
            link
        ]
        process.arguments = arguments

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        // yt-dlp needs the Homebrew bin directory on PATH to find the JavaScript
        // runtime it uses for YouTube's player challenge. Without it the fetch
        // fails with "Requested format is not available".
        process.environment = ProcessEnvironment.cleaned(addingPaths: [tool.deletingLastPathComponent().path])

        let output = CommandOutput()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            output.append(text)
            if let percent = CommandOutput.latestPercent(in: text) {
                progress(percent)
            }
        }

        setRunningProcess(process)

        do {            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            setRunningProcess(nil)
            throw YouTubeImportError.failed(error.localizedDescription)
        }

        while process.isRunning {
            if Task.isCancelled {
                process.terminate()
                break
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }

        pipe.fileHandleForReading.readabilityHandler = nil
        setRunningProcess(nil)

        if Task.isCancelled {
            throw YouTubeImportError.cancelled
        }
        if process.terminationStatus != 0 {
            if output.contains("Requested format is not available") {
                // YouTube's player challenge needs a JavaScript runtime; without
                // one, yt-dlp only sees a limited client and finds no format.
                let hasRuntime = Self.tool(named: "deno") != nil || Self.tool(named: "node") != nil
                if hasRuntime {
                    throw YouTubeImportError.failed("YouTube did not offer a playable video for this link. Update the tool with “brew upgrade yt-dlp” and try again.")
                }
                throw YouTubeImportError.failed("YouTube needs a JavaScript runtime that is missing. Run “brew install deno”, then try this link again.")
            }
            throw YouTubeImportError.failed(output.tail())
        }

        guard let file = Self.newestMediaFile(in: directory) else {
            throw YouTubeImportError.failed("yt-dlp finished but no video file was written.")
        }
        progress(1)
        return file
    }

    func cancel() {
        guard let process = currentProcess(), process.isRunning else { return }
        process.terminate()
    }

    // Locking is kept in small, synchronous helpers so nothing locks across a
    // suspension point.
    private func setRunningProcess(_ process: Process?) {
        lock.lock()
        runningProcess = process
        lock.unlock()
    }

    private func currentProcess() -> Process? {
        lock.lock()
        defer { lock.unlock() }
        return runningProcess
    }

    static func newestMediaFile(in directory: URL) -> URL? {
        let extensions: Set<String> = ["mp4", "mov", "m4v", "webm", "mkv"]
        let contents = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                   includingPropertiesForKeys: nil)) ?? []
        let matches = contents.filter { extensions.contains($0.pathExtension.lowercased()) }
        return matches.first
    }
}

/// Collects yt-dlp's output so errors can be reported in a readable way.
final class CommandOutput {
    private let lock = NSLock()
    private var buffer = ""

    func append(_ text: String) {
        lock.lock()
        buffer += text
        if buffer.count > 8_000 {
            buffer = String(buffer.suffix(4_000))
        }
        lock.unlock()
    }

    func tail() -> String {
        lock.lock()
        defer { lock.unlock() }
        let lines = buffer
            .split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("[download]") }
        return lines.suffix(3).joined(separator: " ")
    }

    func contains(_ needle: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return buffer.range(of: needle, options: .caseInsensitive) != nil
    }

    static func latestPercent(in text: String) -> Double? {
        guard let range = text.range(of: "% of", options: .backwards) else { return nil }
        let prefix = text[text.startIndex..<range.lowerBound]
        let digits = prefix.suffix(7).filter { $0.isNumber || $0 == "." }
        guard let value = Double(digits), value >= 0, value <= 100 else { return nil }
        return value / 100
    }
}
