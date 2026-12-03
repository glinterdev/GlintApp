import AppKit
import Combine
import Foundation

/// Installs yt-dlp for the user, from inside the app, with Homebrew.
///
/// Nothing runs until the person presses the button in the prompt, every line
/// Homebrew prints is shown back to them, and the install can be stopped. Glint
/// only offers this because YouTube links are the one feature that needs a tool
/// it does not ship: GIFs and video files import with nothing extra.
@MainActor
final class ToolInstaller: ObservableObject {
    enum Phase: Equatable {
        case idle
        case running
        case finished
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var log: [String] = []
    @Published private(set) var ytDlpInstalled = YouTubeImporter.isAvailable

    private var process: Process?
    private var watcher: Task<Void, Never>?

    private static let homebrewCandidates = [
        "/opt/homebrew/bin/brew",
        "/usr/local/bin/brew",
        "/usr/bin/brew"
    ]

    static var homebrew: URL? {
        homebrewCandidates
            .map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static var hasHomebrew: Bool {
        homebrew != nil
    }

    var isRunning: Bool {
        phase == .running
    }

    var statusLabel: String {
        if isRunning { return "Installing…" }
        return ytDlpInstalled ? "Installed" : "Not installed"
    }

    var failureMessage: String? {
        if case .failed(let message) = phase {
            return message
        }
        return nil
    }

    /// Looks for the tool again. This is a small filesystem check, so it is
    /// cheap enough to call whenever a view appears.
    func refreshStatus() {
        let installed = YouTubeImporter.isAvailable
        if ytDlpInstalled != installed {
            ytDlpInstalled = installed
        }
    }

    func reset() {
        guard !isRunning else { return }
        log = []
        phase = .idle
        refreshStatus()
    }

    // MARK: - Installing

    func install() {
        guard !isRunning else { return }
        refreshStatus()

        if ytDlpInstalled {
            phase = .finished
            append("yt-dlp is already installed.")
            return
        }

        guard let brew = Self.homebrew else {
            append("Homebrew was not found on this Mac.")
            phase = .failed("Homebrew is not installed. Install it from brew.sh, or download yt-dlp yourself.")
            return
        }

        log = []
        phase = .running
        append("$ brew install yt-dlp")

        // Run through the login shell so Homebrew sees the same environment it
        // would see in Terminal, and retry once after `brew update` if the first
        // attempt fails (a brew whose data has gone stale refuses to install).
        let brewPath = brew.path
        let script = """
        '\(brewPath)' install yt-dlp || {
            echo 'Install failed. Updating Homebrew and trying once more…'
            '\(brewPath)' update
            '\(brewPath)' install yt-dlp
        }
        """

        var environment = ProcessEnvironment.cleaned(addingPaths: [brew.deletingLastPathComponent().path])
        environment["HOMEBREW_NO_ANALYTICS"] = "1"
        environment["HOMEBREW_NO_ENV_HINTS"] = "1"
        environment["HOMEBREW_NO_EMOJI"] = "1"

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", script]
        process.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in
                self?.append(text)
            }
        }

        self.process = process
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            self.process = nil
            phase = .failed(error.localizedDescription)
            return
        }

        watcher = Task { [weak self] in
            while let running = self?.process, running.isRunning {
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            guard let self else { return }

            pipe.fileHandleForReading.readabilityHandler = nil
            let status = self.process?.terminationStatus ?? 1
            self.process = nil
            self.refreshStatus()

            if self.ytDlpInstalled {
                self.phase = .finished
                self.append("Done — yt-dlp is ready.")
            } else if status == 0 {
                self.phase = .failed("Homebrew finished, but yt-dlp was not found where Glint looks for it.")
            } else {
                let detail = self.meaningfulError()
                self.phase = .failed(detail ?? "Homebrew exited with status \(status).")
            }
            self.writeLogFile()
        }
    }

    func cancel() {
        watcher?.cancel()
        watcher = nil
        if let process, process.isRunning {
            process.terminate()
        }
        process = nil
        append("Install stopped.")
        phase = .idle
    }

    // MARK: - Help for people without Homebrew

    func openHomebrewSite() {
        if let url = URL(string: "https://brew.sh") {
            NSWorkspace.shared.open(url)
        }
    }

    func openYtDlpDownloads() {
        if let url = URL(string: "https://github.com/yt-dlp/yt-dlp/releases/latest") {
            NSWorkspace.shared.open(url)
        }
    }

    func copyInstallCommand() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(YouTubeImporter.installHint, forType: .string)
    }

    // MARK: - The log

    static var logFileURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                  in: .userDomainMask,
                                                  appropriateFor: nil,
                                                  create: true))
            ?? URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("Glint", isDirectory: true)
            .appendingPathComponent("logs", isDirectory: true)
            .appendingPathComponent("yt-dlp-install.log", isDirectory: false)
    }

    func copyLog() {
        let text = log.joined(separator: "\n")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text.isEmpty ? "No output was captured." : text, forType: .string)
    }

    func revealLog() {
        let url = Self.logFileURL
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    /// Every install writes its full output here, so a failure can be read later
    /// instead of only appearing once in a sheet.
    private func writeLogFile() {
        let url = Self.logFileURL
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            try log.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        } catch {
            log.append("Could not write the log file: \(error.localizedDescription)")
        }
    }

    /// The most useful line Homebrew printed, instead of only "status 1".
    private func meaningfulError() -> String? {
        let interesting = log.reversed().first { line in
            let lower = line.lowercased()
            return lower.contains("error")
                || lower.contains("no available formula")
                || lower.contains("not writable")
                || lower.contains("failed")
                || lower.contains("denied")
        }
        guard let line = interesting else {
            return log.last.map { String($0.prefix(220)) }
        }
        return line.count > 240 ? String(line.prefix(240)) + "…" : line
    }

    private func append(_ text: String) {
        let lines = text
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else { return }
        log.append(contentsOf: lines.map { String($0) })
        if log.count > 400 {
            log.removeFirst(log.count - 400)
        }
    }
}
