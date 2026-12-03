import AVFoundation
import CoreGraphics
import Foundation

/// Re-encodes a movie once, at import, so the copy that actually plays is
/// already the resolution and frame rate the user asked for. Playback is then a
/// plain hardware decode with no per-frame work.
enum VideoTranscoder {
    static func export(source: URL,
                       destination: URL,
                       settings: PlaybackSettings,
                       info: MediaInfo) async throws -> CGSize {
        let asset = AVURLAsset(url: source)
        let composition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
        composition.renderSize = settings.targetSize(sourceSize: info.displaySize)
        if let frameDuration = settings.frameRate.frameDuration {
            composition.frameDuration = frameDuration
        }

        guard let session = AVAssetExportSession(asset: asset,
                                                presetName: AVAssetExportPresetHighestQuality) else {
            throw ImportFailure.transcodeFailed
        }

        try? FileManager.default.removeItem(at: destination)
        session.videoComposition = composition
        session.shouldOptimizeForNetworkUse = false

        do {
            try await session.export(to: destination, as: .mp4)
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw ImportFailure.transcodeFailed
        }

        return composition.renderSize
    }
}
