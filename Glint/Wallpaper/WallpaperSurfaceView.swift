import AppKit
import AVFoundation
import QuartzCore

/// The contents of a wallpaper window: a video layer, a fallback player layer,
/// and a dimming layer.
///
/// The video layer is fed frame by frame by `FrameFeeder`. The player layer
/// below it exists only for files the reader cannot read at all — it is empty
/// otherwise, so the normal path is still a display layer with no player behind
/// it. There are deliberately no controls, no buttons and no gesture
/// recognisers: the picture cannot be paused and never offers playback UI.
final class WallpaperSurfaceView: NSView {
    private let videoLayer = AVSampleBufferDisplayLayer()
    private let playerLayer = AVPlayerLayer()
    private let dimLayer = CALayer()

    private var renderer: AVSampleBufferVideoRenderer {
        videoLayer.sampleBufferRenderer
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        wantsLayer = true
        let root = CALayer()
        root.backgroundColor = NSColor.black.cgColor
        layer = root

        // The player layer sits *under* the sample-buffer layer: a layer with a
        // picture covers it, an empty one lets it show through, so switching
        // engines never leaves a hole in the picture.
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = NSColor.black.cgColor
        root.addSublayer(playerLayer)

        videoLayer.videoGravity = .resizeAspectFill
        videoLayer.backgroundColor = .clear
        root.addSublayer(videoLayer)

        dimLayer.backgroundColor = NSColor.black.cgColor
        dimLayer.opacity = 0
        root.addSublayer(dimLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("WallpaperSurfaceView is created in code only")
    }

    override var isOpaque: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        videoLayer.frame = bounds
        dimLayer.frame = bounds
        CATransaction.commit()
    }

    /// Empties the renderer's queue but keeps the frame on screen, so a new feed
    /// can start without the desktop going black in between.
    func prepareForFrames() {
        renderer.flush(removingDisplayedImage: false, completionHandler: nil)
    }

    /// Clears the picture, for when a display loses its wallpaper.
    func detach() {
        playerLayer.player = nil
        renderer.flush(removingDisplayedImage: true, completionHandler: nil)
    }

    /// Shows a player's output on this surface. `nil` clears it.
    func attach(player: AVPlayer?) {
        guard playerLayer.player !== player else { return }
        playerLayer.player = player
    }

    func setVideoGravity(_ gravity: AVLayerVideoGravity) {
        if videoLayer.videoGravity != gravity { videoLayer.videoGravity = gravity }
        if playerLayer.videoGravity != gravity { playerLayer.videoGravity = gravity }
    }

    func setDim(_ value: Double) {
        let clamped = Float(min(0.85, max(0, value)))
        guard dimLayer.opacity != clamped else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dimLayer.opacity = clamped
        CATransaction.commit()
    }
}

extension WallpaperSurfaceView: VideoFrameSink {
    var isReadyForMoreMediaData: Bool {
        renderer.isReadyForMoreMediaData
    }

    var requiresFlushToResumeDecoding: Bool {
        renderer.requiresFlushToResumeDecoding
    }

    /// The renderer's own clock. The feeder paces against it instead of the wall
    /// clock, so pausing simply stops this clock rather than unwinding anything.
    var mediaTime: Double {
        CMTimebaseGetTime(renderer.timebase).seconds
    }

    func setClockRunning(_ running: Bool) {
        CMTimebaseSetRate(renderer.timebase, rate: running ? 1 : 0)
    }

    func resetClock(to seconds: Double) {
        CMTimebaseSetTime(renderer.timebase,
                          time: CMTime(seconds: seconds, preferredTimescale: 90_000))
        CMTimebaseSetRate(renderer.timebase, rate: 1)
    }

    /// Drops queued frames but keeps the one that is on screen, so a stalled
    /// decoder can be restarted without the desktop going black.
    func flush() {
        renderer.flush(removingDisplayedImage: false, completionHandler: nil)
    }

    func enqueue(_ sample: CMSampleBuffer) {
        renderer.enqueue(sample)
    }
}
