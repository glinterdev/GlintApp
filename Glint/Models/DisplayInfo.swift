import Foundation
import CoreGraphics

/// A connected display, described in a way that stays stable while the app runs.
/// The identifier is derived from CoreGraphics' display id so a monitor keeps its
/// own wallpaper when it is unplugged and plugged back in.
struct DisplayInfo: Identifiable, Hashable {
    var id: String
    var displayID: UInt32
    var name: String
    /// Global screen coordinates, so the wallpaper window can be placed exactly.
    var frame: CGRect
    var isMain: Bool
    var isBuiltIn: Bool
    var scale: CGFloat
    var pixelSize: CGSize

    var aspect: Double {
        guard frame.height > 0 else { return 16.0 / 9.0 }
        return Double(frame.width / frame.height)
    }

    var pixelLabel: String {
        let width = Int(pixelSize.width.rounded())
        let height = Int(pixelSize.height.rounded())
        guard width > 0, height > 0 else { return "Unknown resolution" }
        return "\(width) × \(height)"
    }

    var shortName: String {
        name.replacingOccurrences(of: " (Main)", with: "")
    }

    var roleLabel: String {
        if isBuiltIn && isMain { return "Built-in · Main" }
        if isBuiltIn { return "Built-in" }
        if isMain { return "Main" }
        return "External"
    }
}
