import Foundation
import CoreMedia
import CoreGraphics
import AVFoundation

/// How frames are timed on a display. `.source` keeps whatever the file provides,
/// which is the cheapest possible path because the decoder output goes straight to
/// the screen with no compositor in between.
enum FrameRateChoice: String, Codable, CaseIterable, Identifiable {
    case source
    case fps24
    case fps30
    case fps60
    case fps120

    var id: String { rawValue }

    var title: String {
        switch self {
        case .source: return "Match source"
        case .fps24: return "24 fps — cinema"
        case .fps30: return "30 fps — efficient"
        case .fps60: return "60 fps — smooth"
        case .fps120: return "120 fps — ProMotion"
        }
    }

    var badge: String {
        switch self {
        case .source: return "Auto"
        case .fps24: return "24"
        case .fps30: return "30"
        case .fps60: return "60"
        case .fps120: return "120"
        }
    }

    var value: Double? {
        switch self {
        case .source: return nil
        case .fps24: return 24
        case .fps30: return 30
        case .fps60: return 60
        case .fps120: return 120
        }
    }

    var frameDuration: CMTime? {
        guard let value else { return nil }
        return CMTime(value: 1, timescale: CMTimeScale(value.rounded()))
    }

    /// Lower frame rates cost less GPU and battery. Used for the efficiency hints.
    var isLight: Bool {
        switch self {
        case .fps24, .fps30: return true
        default: return false
        }
    }
}

enum ResolutionChoice: String, Codable, CaseIterable, Identifiable {
    case source
    case p720
    case p1080
    case p1440
    case p2160

    var id: String { rawValue }

    var title: String {
        switch self {
        case .source: return "Match source"
        case .p720: return "720p"
        case .p1080: return "1080p"
        case .p1440: return "1440p"
        case .p2160: return "4K"
        }
    }

    var maxHeight: CGFloat? {
        switch self {
        case .source: return nil
        case .p720: return 720
        case .p1080: return 1080
        case .p1440: return 1440
        case .p2160: return 2160
        }
    }

    /// Rough pixel count for a 16:9 frame, used for the storage estimate in the UI.
    var approximateMegapixels: Double {
        guard let maxHeight else { return 0 }
        let width = maxHeight * 16 / 9
        return Double(width * maxHeight) / 1_000_000
    }

    var hint: String {
        switch self {
        case .source: return "Sharpest, most GPU work"
        case .p720: return "Lightest on battery"
        case .p1080: return "Recommended"
        case .p1440: return "Sharp on Retina"
        case .p2160: return "Only for 4K panels"
        }
    }
}

enum FillMode: String, Codable, CaseIterable, Identifiable {
    case fill
    case fit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fill: return "Fill"
        case .fit: return "Fit"
        }
    }

    var hint: String {
        switch self {
        case .fill: return "Covers the whole screen, crops edges"
        case .fit: return "Whole frame visible, black bars"
        }
    }

    var videoGravity: AVLayerVideoGravity {
        switch self {
        case .fill: return .resizeAspectFill
        case .fit: return .resizeAspect
        }
    }
}

/// Everything a display needs to know about how to show one wallpaper.
/// Every display gets its own copy of this, so one monitor can run at 1080p/30
/// while another shows the same clip at full resolution.
struct PlaybackSettings: Codable, Hashable {
    var frameRate: FrameRateChoice = .source
    var resolution: ResolutionChoice = .source
    var fill: FillMode = .fill
    /// 0...0.75 black overlay, for people who want a calmer desktop.
    var dim: Double = 0

    static let matching = PlaybackSettings()

    /// Pure passthrough: no video composition, no extra GPU pass.
    var isPassthrough: Bool {
        frameRate == .source && resolution == .source
    }

    var summary: String {
        let rate = frameRate == .source ? "source fps" : "\(frameRate.badge) fps"
        let res = resolution == .source ? "source size" : resolution.title
        return "\(res) · \(rate) · \(fill.title.lowercased())"
    }

    /// The render size a composition should output for a given source size.
    func targetSize(sourceSize: CGSize) -> CGSize {
        var size = sourceSize.width >= 2 && sourceSize.height >= 2
            ? sourceSize
            : CGSize(width: 1920, height: 1080)

        if let maxHeight = resolution.maxHeight, size.height > maxHeight {
            let scale = maxHeight / size.height
            size = CGSize(width: size.width * scale, height: maxHeight)
        }

        // Video composition render sizes must be even numbers.
        let width = max(2, (size.width / 2).rounded() * 2)
        let height = max(2, (size.height / 2).rounded() * 2)
        return CGSize(width: width, height: height)
    }

    /// True when the display needs a video composition to honour these settings.
    /// When this is `false` the player can hand decoded frames straight to the
    /// layer, which is by far the most efficient path.
    ///
    /// A resolution cap only asks for work when it actually shrinks the source:
    /// a 4K file with a 4K cap is left alone rather than being re-encoded for
    /// nothing.
    func needsComposition(sourceSize: CGSize, sourceFrameRate: Double) -> Bool {
        if let maxHeight = resolution.maxHeight, sourceSize.height > maxHeight + 1 {
            return true
        }
        guard let target = frameRate.value else { return false }
        if sourceFrameRate <= 0 { return true }
        return sourceFrameRate > target + 1.5
    }
}

/// One-click quality presets. These are what most people will actually use.
enum PlaybackPreset: String, CaseIterable, Identifiable {
    case matching
    case efficient
    case balanced
    case cinematic

    var id: String { rawValue }

    var title: String {
        switch self {
        case .matching: return "Match source"
        case .efficient: return "Efficient"
        case .balanced: return "Balanced"
        case .cinematic: return "Cinematic"
        }
    }

    var detail: String {
        switch self {
        case .matching: return "No processing at all"
        case .efficient: return "1080p at 30 fps"
        case .balanced: return "1440p at 60 fps"
        case .cinematic: return "1080p at 24 fps"
        }
    }

    var symbol: String {
        switch self {
        case .matching: return "bolt.horizontal"
        case .efficient: return "leaf"
        case .balanced: return "dial.medium"
        case .cinematic: return "film"
        }
    }

    var settings: PlaybackSettings {
        switch self {
        case .matching:
            return PlaybackSettings()
        case .efficient:
            return PlaybackSettings(frameRate: .fps30, resolution: .p1080, fill: .fill, dim: 0)
        case .balanced:
            return PlaybackSettings(frameRate: .fps60, resolution: .p1440, fill: .fill, dim: 0)
        case .cinematic:
            return PlaybackSettings(frameRate: .fps24, resolution: .p1080, fill: .fit, dim: 0)
        }
    }

    static func matching(_ settings: PlaybackSettings) -> PlaybackPreset? {
        allCases.first { preset in
            let candidate = preset.settings
            return candidate.frameRate == settings.frameRate
                && candidate.resolution == settings.resolution
                && candidate.fill == settings.fill
        }
    }
}
