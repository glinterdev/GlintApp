import Foundation

/// What one display shows. Displays follow the global wallpaper until the user
/// gives them one of their own, which is what makes "separate backgrounds for
/// separate displays" work.
struct DisplayAssignment: Codable, Hashable {
    var followsGlobal: Bool = true
    var itemID: UUID?
    /// `nil` means "use the app-wide default playback settings".
    var settings: PlaybackSettings?

    static let following = DisplayAssignment()

    var isCustomised: Bool {
        !followsGlobal || itemID != nil || settings != nil
    }
}
