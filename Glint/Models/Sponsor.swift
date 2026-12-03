import Foundation

/// A sponsorship / advertising placement.
///
/// Glint ships with house placeholders so every slot is visible, and reads an
/// editable `sponsors.json` from Application Support when one exists. That file
/// is where real sponsors, affiliate cards or an ad network's creative go.
struct Sponsor: Identifiable, Codable, Hashable {
    enum Slot: String, Codable, CaseIterable, Identifiable {
        case sidebar
        case homeHero
        case libraryInline
        case settings
        case menuBar

        var id: String { rawValue }

        var title: String {
            switch self {
            case .sidebar: return "Sidebar card"
            case .homeHero: return "Home banner"
            case .libraryInline: return "Library tile"
            case .settings: return "Settings card"
            case .menuBar: return "Menu bar row"
            }
        }

        var hint: String {
            switch self {
            case .sidebar: return "Always in view, under the navigation"
            case .homeHero: return "Wide banner under the live preview"
            case .libraryInline: return "Sits between your wallpapers"
            case .settings: return "Below the preferences"
            case .menuBar: return "One line in the status menu"
            }
        }
    }

    var id: String
    var slot: Slot
    var headline: String
    var body: String
    var cta: String
    var url: String
    var tintHex: String = "5C6BFF"
    /// House placeholders are drawn in a muted "your ad here" style.
    var isPlaceholder: Bool = false
}

struct SponsorBundle: Codable {
    var sponsors: [Sponsor]
}
