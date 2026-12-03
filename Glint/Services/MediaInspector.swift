import AVFoundation
import CoreGraphics
import Foundation

/// What we need to know about one movie file.
struct MediaInfo: Hashable {
    var displaySize: CGSize = .zero
    var naturalSize: CGSize = .zero
    var transform: CGAffineTransform = .identity
    var frameRate: Double = 0
    var duration: Double = 0
    var hasVideo: Bool = false

    static let unknown = MediaInfo()

    var isUsable: Bool {
        hasVideo && displaySize.width >= 2 && displaySize.height >= 2
    }
}

/// Reads size, frame rate and duration without decoding the whole file.
enum MediaInspector {
    static func inspect(url: URL) async -> MediaInfo {
        let asset = AVURLAsset(url: url,
                               options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        var info = MediaInfo()

        if let duration = try? await asset.load(.duration), duration.isValid, duration.seconds.isFinite {
            info.duration = max(0, duration.seconds)
        }

        guard let tracks = try? await asset.load(.tracks) else { return info }
        guard let track = tracks.first(where: { $0.mediaType == .video }) else { return info }

        info.hasVideo = true
        let size = (try? await track.load(.naturalSize)) ?? .zero
        let transform = (try? await track.load(.preferredTransform)) ?? .identity
        let rate = (try? await track.load(.nominalFrameRate)) ?? 0

        info.naturalSize = size
        info.transform = transform
        info.frameRate = Double(rate)

        let transformed = CGRect(origin: .zero, size: size).applying(transform)
        var displaySize = CGSize(width: abs(transformed.width).rounded(),
                                 height: abs(transformed.height).rounded())
        if displaySize.width < 2 || displaySize.height < 2 {
            displaySize = size
        }
        info.displaySize = displaySize
        return info
    }
}
