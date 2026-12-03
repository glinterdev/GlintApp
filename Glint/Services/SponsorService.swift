import AppKit
import Combine
import Foundation

/// Supplies the sponsorship cards. Glint reads `sponsors.json` from its own bundle,
/// and an editable copy in Application Support takes priority, so real campaigns can
/// be swapped in without touching the app.
@MainActor
final class SponsorService: ObservableObject {
    @Published private(set) var sponsors: [Sponsor] = []

    init() {
        reload()
    }

    func reload() {
        if let url = Self.overrideURL,
           let data = try? Data(contentsOf: url),
           let bundle = try? JSONDecoder().decode(SponsorBundle.self, from: data) {
            sponsors = bundle.sponsors
            return
        }
        if let url = Bundle.main.url(forResource: "sponsors", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let bundle = try? JSONDecoder().decode(SponsorBundle.self, from: data) {
            sponsors = bundle.sponsors
            return
        }
        sponsors = Sponsor.defaults
    }

    func sponsors(for slot: Sponsor.Slot) -> [Sponsor] {
        sponsors.filter { $0.slot == slot }
    }

    func openSponsor(_ sponsor: Sponsor) {
        guard let url = URL(string: sponsor.url) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Writes the cards currently loaded to Application Support, so real
    /// campaigns can be edited in place and picked up on the next launch.
    func writeEditableCopy() -> URL? {
        guard let url = Self.editableCopyURL else { return nil }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        let payload = SponsorBundle(sponsors: sponsors.isEmpty ? Sponsor.defaults : sponsors)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else { return nil }
        do {
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    static var overrideURL: URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                       in: .userDomainMask,
                                                       appropriateFor: nil,
                                                       create: true) else { return nil }
        let url = base
            .appendingPathComponent("Glint", isDirectory: true)
            .appendingPathComponent("sponsors.json", isDirectory: false)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Where the app tells the user to put a real campaign file.
    static var editableCopyURL: URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory,
                                                       in: .userDomainMask,
                                                       appropriateFor: nil,
                                                       create: true) else { return nil }
        return base
            .appendingPathComponent("Glint", isDirectory: true)
            .appendingPathComponent("sponsors.json", isDirectory: false)
    }
}

extension Sponsor {
    /// House placeholders, used when no JSON is available. Every slot is filled so
    /// the placements are always visible and easy to inspect.
    static let defaults: [Sponsor] = [
        Sponsor(id: "sidebar-house",
                slot: .sidebar,
                headline: "Your product here",
                body: "Reach people for the whole time they spend on their desktop.",
                cta: "Sponsor Glint",
                url: "https://example.com/sponsor",
                tintHex: "5C6BFF",
                isPlaceholder: true),
        Sponsor(id: "home-hero",
                slot: .homeHero,
                headline: "Made something people leave running all day?",
                body: "The home banner sits under the live preview, the most-looked-at surface in the app.",
                cta: "Book this slot",
                url: "https://example.com/sponsor",
                tintHex: "8A6BFF",
                isPlaceholder: true),
        Sponsor(id: "library-tile",
                slot: .libraryInline,
                headline: "Sponsored tile",
                body: "One square between wallpapers, in the grid people scroll most.",
                cta: "Get placement",
                url: "https://example.com/sponsor",
                tintHex: "3FBF9F",
                isPlaceholder: true),
        Sponsor(id: "settings-support",
                slot: .settings,
                headline: "Support free wallpapers",
                body: "Sponsors keep Glint free to download and free of tracking.",
                cta: "How it works",
                url: "https://example.com/sponsor",
                tintHex: "FF8A5C",
                isPlaceholder: true),
        Sponsor(id: "menu-row",
                slot: .menuBar,
                headline: "Sponsor Glint",
                body: "",
                cta: "Open",
                url: "https://example.com/sponsor",
                tintHex: "5C6BFF",
                isPlaceholder: true)
    ]
}
