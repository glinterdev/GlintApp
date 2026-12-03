import AppKit
import Foundation

/// Checks GitHub Releases for a newer Glint and, on request, installs it.
///
/// A release is one Glint build: the tag is the version (`v1.0.1` or `1.0.1`),
/// and it carries a zip whose name ends in `.zip` with `Glint.app` inside. The
/// check runs at launch and then once a day; nothing is downloaded or installed
/// without the person pressing a button.
@MainActor
final class UpdateService: ObservableObject {
    /// `owner/repo` on GitHub. Empty means updates are not configured yet, and
    /// the check does nothing.
    static let repository = "glinterdev/GlintApp"

    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(version: String, notes: String)
        case downloading(fraction: Double)
        case installing
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastChecked: Date?

    private var pendingVersion: String?
    private var pendingDownloadURL: URL?
    private var dailyTimer: Timer?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
    }

    var isConfigured: Bool {
        !Self.repository.isEmpty && Self.repository.contains("/")
    }

    // MARK: - Scheduling

    /// Checks once at launch and then every twenty-four hours.
    func startAutomaticChecks(enabled: Bool) {
        dailyTimer?.invalidate()
        dailyTimer = nil
        guard enabled else { return }

        Task { await check(userInitiated: false) }
        dailyTimer = Timer.scheduledTimer(withTimeInterval: 24 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.check(userInitiated: false)
            }
        }
    }

    // MARK: - Checking

    /// Asks GitHub for the latest release. `userInitiated` decides whether a
    /// failure or "up to date" is shown, since a background check stays quiet.
    func check(userInitiated: Bool) async {
        guard isConfigured else {
            if userInitiated {
                phase = .failed("Updates are not set up for this build yet.")
            }
            return
        }

        if case .downloading = phase { return }
        if case .installing = phase { return }

        phase = .checking
        defer { lastChecked = Date() }

        do {
            let release = try await latestRelease()
            let remote = Self.versionNumber(from: release.tag_name)

            guard let asset = release.assets.first(where: { Self.isInstallerAsset($0.name) }) else {
                phase = userInitiated ? .failed("The latest release has no Glint .dmg for Apple silicon attached.") : .idle
                return
            }

            if Self.isNewer(remote, than: Self.currentVersion) {
                pendingVersion = remote
                pendingDownloadURL = URL(string: asset.browser_download_url)
                phase = .available(version: remote, notes: release.body ?? "")
            } else {
                phase = userInitiated ? .upToDate : .idle
            }
        } catch {
            phase = userInitiated ? .failed(error.localizedDescription) : .idle
        }
    }

    // MARK: - Installing

    /// Downloads the release zip, unpacks it, and replaces the running app.
    /// Glint relaunches itself from the new copy once the swap has happened.
    func install() async {
        guard let url = pendingDownloadURL, let version = pendingVersion else { return }

        do {
            phase = .downloading(fraction: 0)
            let zip = try await download(url) { [weak self] fraction in
                Task { @MainActor in
                    self?.phase = .downloading(fraction: fraction)
                }
            }

            phase = .installing
            let newApp = try unpack(zip)
            try replaceRunningApp(with: newApp)
            PlaybackLog.note("updated to \(version); relaunching")
            relaunch()
        } catch {
            phase = .failed("The update did not install: \(error.localizedDescription)")
        }
    }

    // MARK: - GitHub

    private struct Release: Decodable {
        let tag_name: String
        let body: String?
        let assets: [Asset]
    }

    private struct Asset: Decodable {
        let name: String
        let browser_download_url: String
    }

    private func latestRelease() async throws -> Release {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest") else {
            throw UpdateError.badURL
        }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Glint-Updater", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw UpdateError.noResponse }
        switch http.statusCode {
        case 200:
            return try JSONDecoder().decode(Release.self, from: data)
        case 404:
            throw UpdateError.noReleases
        case 403, 429:
            throw UpdateError.rateLimited
        default:
            throw UpdateError.server(http.statusCode)
        }
    }

    /// Streams the zip to a temporary file, reporting progress.
    private func download(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let (bytes, response) = try await URLSession.shared.bytes(from: url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw UpdateError.server((response as? HTTPURLResponse)?.statusCode ?? 0)
        }

        let total = Double(response.expectedContentLength)
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("GlintUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Glint.dmg")

        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }

        var buffer = Data()
        var received = 0.0
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= 256 * 1024 {
                try handle.write(contentsOf: buffer)
                received += Double(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if total > 0 { progress(min(1, received / total)) }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
        }
        progress(1)
        return file
    }

    /// Mounts the disk image read-only, copies `Glint.app` out of it, and
    /// unmounts again. `ditto` copies the bundle with its signature and
    /// permissions intact.
    private func unpack(_ image: URL) throws -> URL {
        let folder = image.deletingLastPathComponent()
        let mount = folder.appendingPathComponent("mount", isDirectory: true)
        let staged = folder.appendingPathComponent("Glint.app", isDirectory: true)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)

        try run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-noautoopen", "-readonly", "-quiet",
                                     "-mountpoint", mount.path, image.path])
        defer {
            try? run("/usr/bin/hdiutil", ["detach", "-quiet", mount.path])
        }

        let source = mount.appendingPathComponent("Glint.app", isDirectory: true)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw UpdateError.noAppInZip
        }
        try run("/usr/bin/ditto", [source.path, staged.path])
        return staged
    }

    /// Puts the new bundle where the running one lives. The old copy is moved
    /// aside first, so a failure leaves the working app in place.
    private func replaceRunningApp(with newApp: URL) throws {
        let current = Bundle.main.bundleURL
        let backup = current.deletingLastPathComponent()
            .appendingPathComponent(".Glint-previous-\(UUID().uuidString).app")

        do {
            try FileManager.default.moveItem(at: current, to: backup)
        } catch {
            throw UpdateError.cannotReplace(current.path)
        }

        do {
            try FileManager.default.copyItem(at: newApp, to: current)
            try? FileManager.default.removeItem(at: backup)
        } catch {
            try? FileManager.default.moveItem(at: backup, to: current)
            throw error
        }
    }

    /// Starts the installed copy and quits this one.
    private func relaunch() {
        // The path is passed as an argument, never spliced into a shell string,
        // so a folder name with a quote or a space cannot break the relaunch.
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundleURL.path]
        try? helper.run()
        NSApp.terminate(nil)
    }

    private func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw UpdateError.tool(message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: - Versions

    /// The release asset Glint installs from: a disk image for Apple silicon.
    static func isInstallerAsset(_ name: String) -> Bool {
        name.lowercased().hasSuffix(".dmg")
    }

    /// `v1.2.3` and `1.2.3` both become `1.2.3`.
    static func versionNumber(from tag: String) -> String {
        var value = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("v") {
            value.removeFirst()
        }
        return value
    }

    /// Compares dotted numbers component by component, so `1.10` is newer than `1.9`.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }
}

enum UpdateError: LocalizedError {
    case badURL
    case noResponse
    case noReleases
    case rateLimited
    case server(Int)
    case noAppInZip
    case cannotReplace(String)
    case tool(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "The update address is not valid."
        case .noResponse: return "GitHub did not answer."
        case .noReleases: return "No release has been published yet."
        case .rateLimited: return "GitHub is limiting requests for now. Try again later."
        case .server(let code): return "GitHub answered with an error (\(code))."
        case .noAppInZip: return "The download did not contain Glint.app."
        case .cannotReplace(let path): return "Glint could not replace \(path). Move it to a writable folder and try again."
        case .tool(let message): return message.isEmpty ? "A system tool failed." : message
        }
    }
}
