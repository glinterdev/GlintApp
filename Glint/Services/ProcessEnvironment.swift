import Foundation

/// Child processes started by a GUI app inherit a minimal `PATH` and whatever the
/// launcher injected — Xcode adds `DYLD_*` and other debug variables that break
/// Homebrew's bundled Ruby.
///
/// Homebrew's binaries, and the JavaScript runtime yt-dlp needs to get past
/// YouTube's player challenges, live in a Homebrew bin directory that is *not*
/// on a GUI app's `PATH`. Without it yt-dlp falls back to a limited client and
/// fails with "Requested format is not available". So every child process Glint
/// starts gets this cleaned-up environment.
enum ProcessEnvironment {
    static let extraPaths = [
        "/opt/homebrew/bin",
        "/opt/homebrew/sbin",
        "/usr/local/bin",
        "/opt/local/bin"
    ]

    static func cleaned(addingPaths paths: [String] = []) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment

        for key in Array(environment.keys) {
            let upper = key.uppercased()
            if upper.hasPrefix("DYLD_")
                || upper.hasPrefix("__XCODE")
                || upper.hasPrefix("XCTEST")
                || upper.hasPrefix("XCINJECT")
                || upper.hasPrefix("OS_ACTIVITY")
                || upper == "MEMORY_PRESSURE_WATCH" {
                environment.removeValue(forKey: key)
            }
        }

        var components: [String] = paths
        components.append(contentsOf: extraPaths)
        if let existing = environment["PATH"] {
            components.append(contentsOf: existing.split(separator: ":").map(String.init))
        }
        components.append(contentsOf: ["/usr/bin", "/bin", "/usr/sbin", "/sbin"])

        var seen = Set<String>()
        let unique = components.filter { !$0.isEmpty && seen.insert($0).inserted }
        environment["PATH"] = unique.joined(separator: ":")

        if environment["LANG"] == nil {
            environment["LANG"] = "en_US.UTF-8"
        }
        return environment
    }
}
