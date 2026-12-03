import Foundation

enum Page: String, CaseIterable, Identifiable {
    case home
    case library
    case displays
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Now showing"
        case .library: return "Library"
        case .displays: return "Displays"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "play.rectangle"
        case .library: return "square.grid.2x2"
        case .displays: return "display"
        case .settings: return "gearshape"
        }
    }

    var caption: String {
        switch self {
        case .home: return "Your desktop right now"
        case .library: return "Your GIFs and videos"
        case .displays: return "One wallpaper per screen"
        case .settings: return "Quality and battery"
        }
    }
}
