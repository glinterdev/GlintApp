import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO

/// GIFs are expensive to play: every frame is a separate image that has to be
/// decoded and composited on the CPU. So a GIF is converted once, at import, into
/// a normal H.264 movie. After that it plays through the same hardware path as
/// any other video, loops seamlessly, and costs almost nothing to run.
enum GIFTranscoder {
    struct Output: Hashable {
        var width: Int
        var height: Int
        var duration: Double
        var frameRate: Double
    }

    static func isGIF(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "gif"
    }

    static func convert(source: URL,
                        destination: URL,
                        maxHeight: CGFloat,
                        frameRate: Double,
                        progress: ((Double) -> Void)? = nil) throws -> Output {
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL,
                                                          [kCGImageSourceShouldCache: false] as CFDictionary) else {
            throw ImportFailure.unreadable
        }
        let count = CGImageSourceGetCount(imageSource)
        guard count > 0 else { throw ImportFailure.unreadable }

        var delays: [Double] = []
        delays.reserveCapacity(count)
        for index in 0..<count {
            delays.append(frameDelay(source: imageSource, index: index))
        }

        guard let firstFrame = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
            throw ImportFailure.unreadable
        }

        var width = Double(firstFrame.width)
        var height = Double(firstFrame.height)
        guard width >= 2, height >= 2 else { throw ImportFailure.unreadable }
        if height > Double(maxHeight) {
            let scale = Double(maxHeight) / height
            width *= scale
            height = Double(maxHeight)
        }
        let outputWidth = max(2, Int((width / 2).rounded()) * 2)
        let outputHeight = max(2, Int((height / 2).rounded()) * 2)
        let fps = max(1, min(frameRate, 60))

        try? FileManager.default.removeItem(at: destination)
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)

        let bitRate = max(3_000_000, Int(Double(outputWidth * outputHeight) * fps * 0.12))
        let compression: [String: Any] = [
            AVVideoAverageBitRateKey: bitRate,
            AVVideoMaxKeyFrameIntervalKey: max(1, Int(fps * 2)),
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoAllowFrameReorderingKey: false
        ]
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: outputWidth,
            AVVideoHeightKey: outputHeight,
            AVVideoCompressionPropertiesKey: compression
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false

        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: outputWidth,
            kCVPixelBufferHeightKey as String: outputHeight
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
                                                          sourcePixelBufferAttributes: attributes)

        guard writer.canAdd(input) else { throw ImportFailure.transcodeFailed }
        writer.add(input)
        guard writer.startWriting() else {
            throw writer.error ?? ImportFailure.transcodeFailed
        }
        writer.startSession(atSourceTime: .zero)

        var frameIndex = 0
        var totalDuration = 0.0
        progress?(0)

        for index in 0..<count {
            let delay = delays[index]
            let repeats = max(1, Int((delay * fps).rounded()))

            autoreleasepool {
                guard let frame = CGImageSourceCreateImageAtIndex(imageSource, index, nil) else { return }
                for _ in 0..<repeats {
                    var waited = 0
                    while !input.isReadyForMoreMediaData && writer.status == .writing && waited < 4_000 {
                        Thread.sleep(forTimeInterval: 0.002)
                        waited += 1
                    }
                    guard input.isReadyForMoreMediaData else { return }
                    guard let pool = adaptor.pixelBufferPool else { return }
                    var buffer: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
                          let buffer else { return }
                    fill(buffer: buffer, with: frame, width: outputWidth, height: outputHeight)
                    let presentationTime = CMTime(value: CMTimeValue(frameIndex),
                                                  timescale: CMTimeScale(fps.rounded()))
                    adaptor.append(buffer, withPresentationTime: presentationTime)
                    frameIndex += 1
                }
            }

            totalDuration += delay
            progress?(Double(index + 1) / Double(count))
        }

        input.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting { semaphore.signal() }
        semaphore.wait()

        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: destination)
            throw writer.error ?? ImportFailure.transcodeFailed
        }

        return Output(width: outputWidth,
                      height: outputHeight,
                      duration: totalDuration,
                      frameRate: fps)
    }

    /// GIF frame delays are stored per frame, with an optional "unclamped" value.
    private static func frameDelay(source: CGImageSource, index: Int) -> Double {
        let fallback = 0.1
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
            return fallback
        }
        if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0.02 {
            return min(unclamped, 1.0)
        }
        if let delay = gif[kCGImagePropertyGIFDelayTime] as? Double, delay > 0.02 {
            return min(delay, 1.0)
        }
        return fallback
    }

    /// Draws a GIF frame into a pixel buffer, filling the frame and cropping
    /// whatever does not fit. Transparency becomes black, which is what a desktop
    /// wallpaper would show anyway.
    private static func fill(buffer: CVPixelBuffer, with image: CGImage, width: Int, height: Int) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        guard let context = CGContext(data: base,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: bytesPerRow,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue) else { return }

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(NSColor.black.cgColor)
        context.fill(bounds)

        let imageAspect = Double(image.width) / Double(max(1, image.height))
        let frameAspect = Double(width) / Double(max(1, height))
        var drawRect = bounds
        if imageAspect > frameAspect {
            let drawWidth = Double(height) * imageAspect
            drawRect = CGRect(x: (Double(width) - drawWidth) / 2,
                              y: 0,
                              width: drawWidth,
                              height: Double(height))
        } else {
            let drawHeight = Double(width) / imageAspect
            drawRect = CGRect(x: 0,
                              y: (Double(height) - drawHeight) / 2,
                              width: Double(width),
                              height: drawHeight)
        }
        context.interpolationQuality = .high
        context.draw(image, in: drawRect)
    }
}
