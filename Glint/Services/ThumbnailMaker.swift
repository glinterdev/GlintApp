import AVFoundation
import AppKit
import CoreGraphics
import Foundation

/// Builds the small JPEG previews shown in the library, and pulls a tint colour
/// out of them so the glass UI can match what is on screen.
enum ThumbnailMaker {
    struct Result {
        var fileName: String
        var tintHex: String
    }

    static func write(for url: URL, into directory: URL, name: String, quality: Double = 0.82) async -> Result? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 720, height: 720)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.35, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.35, preferredTimescale: 600)

        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        var seconds = 0.4
        if duration.isFinite, duration > 1.0 {
            seconds = min(duration * 0.25, 3.0)
        }
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)

        guard let frame = try? await generator.image(at: time) else { return nil }
        return write(cgImage: frame.image, into: directory, name: name, quality: quality)
    }

    static func write(cgImage: CGImage, into directory: URL, name: String, quality: Double = 0.82) -> Result? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) else {
            return nil
        }
        let destination = directory.appendingPathComponent(name)
        do {
            try data.write(to: destination)
        } catch {
            return nil
        }
        return Result(fileName: name, tintHex: ColorSampler.hex(from: cgImage))
    }
}

/// Averages a frame down to one pixel and returns a slightly lifted colour, so
/// it reads well as a tint on dark glass.
enum ColorSampler {
    static func hex(from image: CGImage) -> String {
        var pixel: [UInt8] = [0, 0, 0, 0]
        guard let context = CGContext(data: &pixel,
                                      width: 1,
                                      height: 1,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return "5C6BFF"
        }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))

        let red = lift(pixel[0])
        let green = lift(pixel[1])
        let blue = lift(pixel[2])
        return String(format: "%02X%02X%02X", red, green, blue)
    }

    private static func lift(_ value: UInt8) -> Int {
        min(255, Int(Double(value) * 1.12) + 26)
    }
}
