import AppKit
import AVFoundation
import Foundation

/// One display's wallpaper: a window, an engine, and a watchdog.
///
/// Two engines can draw the picture. The first choice is `FrameFeeder`, which
/// reads the movie itself and enqueues frames into the window's display layer —
/// no player clock exists, so there is nothing that can stall while claiming to
/// play. If the file cannot be read at all, the surface falls back to an
/// `AVPlayer` driven by `AVPlayerLooper` on the layer underneath. A black
/// desktop is never an acceptable outcome, so the second engine exists purely to
/// put *something* on the screen when the first cannot.
@MainActor
final class DisplaySurface {
    private enum Engine {
        /// Frames read from the file by `FrameFeeder`.
        case frames
        /// `AVQueuePlayer` + `AVPlayerLooper`, only as a fallback.
        case player
    }

    private(set) var display: DisplayInfo
    private let window: WallpaperWindow
    private let surfaceView: WallpaperSurfaceView
    private let feeder = FrameFeeder()

    private var wallpaper: WallpaperItem?
    private var itemID: UUID?
    private var fileURL: URL?
    private var settings = PlaybackSettings()
    private var composition: AVVideoComposition?
    private var generation = 0
    private var shouldPlay = true
    private var isOccluded = false

    private var engine: Engine = .frames
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?

    // Watchdog state.
    private var lastFrames = 0
    private var lastPlayerTime = Double.nan
    /// Consecutive checks with no progress.
    private var stalledChecks = 0
    /// When the picture was last rebuilt, so a fault cannot turn into a loop.
    private var recentRebuilds: [Date] = []
    /// Rate limit for log lines, so a fault writes one line and not one a second.
    private var lastLogged = Date.distantPast

    init(display: DisplayInfo) {
        self.display = display
        window = WallpaperWindow(frame: display.frame)
        surfaceView = WallpaperSurfaceView(frame: CGRect(origin: .zero, size: display.frame.size))
        surfaceView.autoresizingMask = [.width, .height]
        window.contentView = surfaceView
        window.orderFrontRegardless()
    }

    var windowForOcclusion: NSWindow {
        window
    }

    func move(to newDisplay: DisplayInfo) {
        let moved = newDisplay.frame != display.frame
        display = newDisplay
        if moved {
            window.setFrame(newDisplay.frame, display: true)
        }
        window.orderFrontRegardless()
    }

    func raise() {
        window.orderFrontRegardless()
    }

    func show(item: WallpaperItem, url: URL, settings: PlaybackSettings) {
        wallpaper = item
        let sameItem = itemID == item.id && fileURL == url
        if sameItem {
            let needsRebuild = self.settings.frameRate != settings.frameRate
                || self.settings.resolution != settings.resolution
            self.settings = settings
            surfaceView.setVideoGravity(settings.fill.videoGravity)
            surfaceView.setDim(settings.dim)
            if needsRebuild {
                build(item: item, url: url, settings: settings)
            } else {
                applyPlaybackState()
            }
            return
        }

        itemID = item.id
        fileURL = url
        self.settings = settings
        build(item: item, url: url, settings: settings)
    }

    func setShouldPlay(_ play: Bool) {
        guard shouldPlay != play else { return }
        shouldPlay = play
        applyPlaybackState()
    }

    func setOccluded(_ occluded: Bool) {
        guard isOccluded != occluded else { return }
        isOccluded = occluded
        applyPlaybackState()
    }

    /// Called by the watchdog every second.
    ///
    /// The question is whether the picture is actually moving, which neither
    /// engine can lie about: the frame feed either handed over a frame or it did
    /// not, and the player's clock either advanced or it did not.
    func reassertPlayback() {
        guard shouldPlay, !isOccluded else { return }
        switch engine {
        case .frames: checkFrames()
        case .player: checkPlayer()
        }
    }

    func close() {
        generation += 1
        stopEngines()
        feeder.onFailure = nil
        surfaceView.detach()
        itemID = nil
        fileURL = nil
        window.orderOut(nil)
        window.contentView = nil
    }

    // MARK: - Building

    private func build(item: WallpaperItem, url: URL, settings: PlaybackSettings) {
        generation += 1
        let currentGeneration = generation
        stopEngines()
        engine = .frames
        surfaceView.setDim(settings.dim)
        surfaceView.setVideoGravity(settings.fill.videoGravity)
        lastFrames = 0
        lastPlayerTime = .nan
        stalledChecks = 0

        Task { @MainActor [weak self] in
            let info = await MediaInspector.inspect(url: url)
            guard let self, self.generation == currentGeneration else { return }

            let asset = AVURLAsset(url: url,
                                   options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
            guard let tracks = try? await asset.loadTracks(withMediaType: .video),
                  let track = tracks.first else {
                PlaybackLog.note("no video track in \(url.lastPathComponent)")
                return
            }
            guard self.generation == currentGeneration else { return }

            // A composition is only needed when a cap has to be applied or the
            // track is rotated; otherwise the samples go to the layer as they
            // are stored, which is the cheapest path there is.
            var composition: AVVideoComposition?
            if settings.needsComposition(sourceSize: info.displaySize,
                                          sourceFrameRate: info.frameRate)
                || info.transform != .identity {
                composition = await Self.composition(for: asset, info: info, settings: settings)
            }
            guard self.generation == currentGeneration else { return }

            self.composition = composition
            self.startFrames(asset: asset, track: track, composition: composition, duration: info.duration)
        }
    }

    private func startFrames(asset: AVURLAsset,
                             track: AVAssetTrack,
                             composition: AVVideoComposition?,
                             duration: Double) {
        engine = .frames
        stopPlayer()

        feeder.onFailure = { [weak self] reason in
            Task { @MainActor in
                self?.feedFailed(reason)
            }
        }
        // Empty the queue first: the new feed starts its clock at zero, and a
        // frame left over from the old one would sit in the future.
        surfaceView.prepareForFrames()
        feeder.start(asset: asset,
                     track: track,
                     composition: composition,
                     duration: duration,
                     sink: surfaceView)
        feeder.setRunning(shouldPlay && !isOccluded)
    }

    /// The reader could not read this file. The player engine can still decode
    /// it, which is worth more than a black desktop.
    private func feedFailed(_ reason: String) {
        guard engine == .frames, shouldPlay else { return }
        log("frame feed gave up (\(reason)); switching this display to the player engine")
        startPlayer()
    }

    private func startPlayer() {
        guard let fileURL else { return }
        engine = .player
        feeder.stop()
        stopPlayer()
        // A frozen frame left in the sample-buffer layer would sit on top of the
        // player, so it is cleared before the player takes the surface.
        surfaceView.detach()

        let asset = AVURLAsset(url: fileURL,
                               options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = composition

        let queue = AVQueuePlayer()
        queue.isMuted = true
        queue.volume = 0
        queue.actionAtItemEnd = .none
        // A wallpaper must not keep the display awake by itself; the app decides
        // that with a single activity for all displays.
        queue.preventsDisplaySleepDuringVideoPlayback = false

        looper = AVPlayerLooper(player: queue, templateItem: item)
        player = queue
        surfaceView.attach(player: queue)
        lastPlayerTime = .nan
        stalledChecks = 0
        applyPlaybackState()
    }

    private func applyPlaybackState() {
        let playing = shouldPlay && !isOccluded
        feeder.setRunning(playing)
        guard let player else { return }
        if playing {
            player.play()
        } else {
            player.pause()
        }
    }

    // MARK: - Teardown

    private func stopEngines() {
        feeder.stop()
        stopPlayer()
    }

    private func stopPlayer() {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player = nil
        surfaceView.attach(player: nil)
    }

    // MARK: - Watchdog

    private func checkFrames() {
        // A feed that is holding a frame on purpose is not stalled: a still shot
        // in a variable-frame-rate file can keep one frame up for seconds.
        if feeder.isPacing {
            lastFrames = feeder.framesShown
            stalledChecks = 0
            return
        }

        let frames = feeder.framesShown
        let behind = feeder.behindClock

        // Two things count as a frozen picture. Frames that stop being handed
        // over is the obvious one. The other is the renderer's clock running on
        // past the last frame it was given: the feed is healthy, but the layer
        // is not taking what it is handed, so the picture is standing still.
        if frames != lastFrames && behind < 1.0 {
            lastFrames = frames
            stalledChecks = 0
            return
        }

        stalledChecks += 1
        guard stalledChecks >= 2 else { return }
        stalledChecks = 0

        // Nothing has ever come out of the reader. Waiting will only leave the
        // screen black, so hand the file to the other engine.
        if feeder.passes == 0 {
            log("the reader never produced a frame (\(feeder.failureReason ?? "no reason given")); switching this display to the player engine")
            startPlayer()
            return
        }

        log(String(format: "picture stalled (behind=%.1fs passes=%d frames=%d occluded=%d visible=%@)",
                   behind, feeder.passes, frames,
                   window.occlusionState.rawValue, window.isVisible ? "true" : "false"))

        let now = Date()
        recentRebuilds = recentRebuilds.filter { now.timeIntervalSince($0) < 60 }
        if recentRebuilds.count >= 3 {
            // Three rebuilds in a minute is not a hiccup. The player engine is
            // the last thing that can put a picture on this screen.
            log("three rebuilds in a minute, switching this display to the player engine")
            recentRebuilds.removeAll()
            startPlayer()
            return
        }
        recentRebuilds.append(now)

        if let wallpaper, let fileURL {
            build(item: wallpaper, url: fileURL, settings: settings)
        }
    }

    private func checkPlayer() {
        guard let player else { return }
        let time = player.currentTime().seconds
        if time.isFinite, time != lastPlayerTime {
            lastPlayerTime = time
            stalledChecks = 0
            return
        }

        stalledChecks += 1
        guard stalledChecks >= 2 else { return }
        stalledChecks = 0

        log("the player has not advanced for 2s (rate=\(player.rate) state=\(player.timeControlStatus.rawValue)); restarting it")

        let now = Date()
        recentRebuilds = recentRebuilds.filter { now.timeIntervalSince($0) < 60 }
        guard recentRebuilds.count < 3 else { return }
        recentRebuilds.append(now)
        startPlayer()
    }

    private func log(_ message: String) {
        let now = Date()
        guard now.timeIntervalSince(lastLogged) > 5 else { return }
        lastLogged = now
        PlaybackLog.note(message)
    }

    // MARK: - Composition

    private static func composition(for asset: AVURLAsset,
                                      info: MediaInfo,
                                      settings: PlaybackSettings) async -> AVVideoComposition? {
        guard let composition = try? await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset) else {
            return nil
        }
        composition.renderSize = settings.targetSize(sourceSize: info.displaySize)
        if let frameDuration = settings.frameRate.frameDuration {
            composition.frameDuration = frameDuration
        }
        return composition
    }
}
