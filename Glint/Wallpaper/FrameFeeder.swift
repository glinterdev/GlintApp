import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import QuartzCore

/// Anything that can show video frames.
///
/// The wallpaper uses `AVSampleBufferDisplayLayer`; the protocol exists so the
/// feeder can be exercised without a window.
///
/// The sink owns the clock. The feeder keeps the sink's queue topped up and the
/// sink decides when each frame is shown — not the other way round. Handing a
/// frame over exactly when it is due means the sink can never look ahead, and
/// every hiccup in the feeder appears on screen as a stutter.
protocol VideoFrameSink: AnyObject {
    var isReadyForMoreMediaData: Bool { get }
    var requiresFlushToResumeDecoding: Bool { get }
    /// The sink's clock, in media seconds.
    var mediaTime: Double { get }
    /// Freezes or restarts that clock. Used for pausing, so a pause costs no
    /// rewind and no flush when it ends.
    func setClockRunning(_ running: Bool)
    /// Puts the clock at `seconds`. Only used once per feed, before the first
    /// frame is handed over.
    func resetClock(to seconds: Double)
    /// Drops frames that are queued but not yet shown. The frame on screen stays.
    func flush()
    func enqueue(_ sample: CMSampleBuffer)
}

/// Plays a movie by reading it and handing the frames to a display layer.
///
/// There is deliberately no `AVPlayer` here. An `AVPlayer` drives its clock from
/// the renderer's display link, so when that link stops being serviced its clock
/// stops while it still reports `rate = 1`, `state = playing` — the desktop
/// freezes on a stale frame and nothing in the app can tell why.
///
/// **How the loop works.** Every pass of the file is re-timed onto one
/// continuous media clock: pass two's frames start where pass one's ended, pass
/// three's where pass two's ended, and so on. The renderer therefore sees a
/// single unbroken stream of timestamps and is never flushed, rewound or
/// re-primed at a loop. That matters: flushing an `AVSampleBufferDisplayLayer`
/// tears down its decoder, and the frames after a flush have to start a decoder
/// from scratch — a visible pause at the end of every loop, and exactly the
/// fault this engine exists to avoid.
///
/// **How a pass ends.** On the file's own samples, not on the container's
/// duration. A file whose header claims twice the length of the video it really
/// holds — which is what some downloaded "live wallpaper" streams look like —
/// carries one sample stamped at that fake end. Scheduling it would hold the
/// last picture for the missing seconds on every loop, which is a pause nobody
/// can explain. That marker is recognised and the loop runs over the video
/// itself.
///
/// When the file cannot be read at all, `onFailure` fires **once** on the main
/// queue and the feed stops; `DisplaySurface` then hands the display to the
/// `AVPlayer` engine rather than leaving a black screen.
final class FrameFeeder: @unchecked Sendable {
    /// How samples are read out of the file, cheapest first.
    enum Reading: Hashable {
        /// Compressed, exactly as stored. The display layer runs the decoder.
        case passthrough
        /// Rendered through the video composition, in whatever pixel format the
        /// composition produces. This is the path a resolution or frame-rate cap
        /// needs.
        case renderNative
        /// The same composition pinned to BGRA, for machines that will not hand
        /// out their native format.
        case renderBGRA
        /// Decoded to BGRA by the reader; the layer only displays it.
        case decoded
    }

    /// How far ahead of the renderer's clock the feed runs, in seconds. Enough
    /// for the renderer to schedule smoothly and to ride out a loop join, small
    /// enough that a pause takes effect at once.
    private static let lookahead = 0.2

    private let queue = DispatchQueue(label: "com.local.Glint.frames", qos: .userInitiated)

    // MARK: - Shared state, guarded by `stateLock`

    private let stateLock = NSLock()
    private var running = false
    /// Nothing is fed until `start()`. It starts `true` so a feeder that is only
    /// ever stopped never spins.
    private var disposed = true
    private var generation = 0
    private var enqueuedFrames = 0
    private var completedPasses = 0
    private var lastFailure: String?
    private var reportedFailure = false
    /// True while the feed is waiting for the clock rather than stuck. A still
    /// shot in a variable-frame-rate file can hold one frame for seconds, and
    /// that is content, not a stall.
    private var pacing = false
    /// The renderer's clock as of the last turn of the feed loop, and the media
    /// time of the last frame handed over. Their difference is how far the
    /// picture has fallen behind the feed.
    private var clockNow = 0.0
    private var lastEnqueuedMedia = 0.0
    private var failureHandler: (@Sendable (String) -> Void)?

    // MARK: - Used only on `queue`

    private var asset: AVURLAsset?
    private var track: AVAssetTrack?
    private var composition: AVVideoComposition?
    private var sink: (any VideoFrameSink)?
    private var reader: AVAssetReader?
    private var output: AVAssetReaderOutput?
    private var reading: Reading = .passthrough
    /// Modes this file has already refused, so they are not retried every loop.
    private var refusedModes: Set<Reading> = []
    /// Whether the "cap could not be applied" line has been written already.
    private var loggedCompositionFallback = false
    /// Whether the "this timeline is longer than the video" line has been written.
    private var loggedFakeEnd = false
    /// The file's declared duration, used only when the samples cannot measure a
    /// length of their own.
    private var declaredDuration = 0.0
    /// When the last loop join was written to the log.
    private var lastJoinLog: CFAbsoluteTime = 0
    /// Frames skipped because they carry no timestamp at all.
    private var droppedTimelessSamples = 0

    // Pass bookkeeping. Every pass of the file is mapped onto one continuous
    // clock, and these describe where the current pass sits on it.
    private var held: CMSampleBuffer?
    private var passBase = 0.0
    private var passFirstPTS = 0.0
    private var passLength = 0.0
    private var longestRelative = 0.0
    private var tailDuration = 0.0
    private var typicalStep = 1.0 / 30.0
    private var haveAnchor = false
    private var startedClock = false

    /// Called on the main queue, once, when the feed cannot continue at all.
    var onFailure: (@Sendable (String) -> Void)? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return failureHandler
        }
        set {
            stateLock.lock()
            failureHandler = newValue
            stateLock.unlock()
        }
    }

    // MARK: - Lifecycle

    /// Starts from the top of the file. Any previous feed is abandoned.
    ///
    /// The asset and the track must come from the *same* `AVURLAsset` object: a
    /// track from one asset handed to a reader built for another is not a
    /// supported pairing, and the reader rejects it.
    func start(asset: AVURLAsset,
               track: AVAssetTrack,
               composition: AVVideoComposition?,
               duration: Double,
               sink: any VideoFrameSink) {
        stateLock.lock()
        generation += 1
        let mine = generation
        running = true
        disposed = false
        enqueuedFrames = 0
        completedPasses = 0
        lastFailure = nil
        reportedFailure = false
        pacing = false
        clockNow = 0
        lastEnqueuedMedia = 0
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            self.reader?.cancelReading()
            self.reader = nil
            self.output = nil
            self.refusedModes.removeAll()
            self.loggedCompositionFallback = false
            self.loggedFakeEnd = false
            self.lastJoinLog = 0
            self.droppedTimelessSamples = 0
            self.declaredDuration = duration.isFinite && duration > 0.05 ? duration : 0
            self.asset = asset
            self.track = track
            self.composition = composition
            self.sink = sink
            self.reading = composition == nil ? .passthrough : .renderNative
            self.startedClock = false
            self.passBase = 0
            self.resetPass()
            self.pump(generation: mine)
        }
    }

    /// Stops feeding and forgets the sink. The picture that is on screen stays
    /// there until someone replaces or clears it.
    func stop() {
        stateLock.lock()
        disposed = true
        running = false
        pacing = false
        generation += 1
        stateLock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            self.reader?.cancelReading()
            self.reader = nil
            self.output = nil
            self.sink?.flush()
            self.sink = nil
            self.held = nil
        }
    }

    /// Pauses or resumes the feed. The reader is kept and the clock is frozen,
    /// so resuming continues from the frame that was on screen — no rewind, no
    /// flush, no decoder restart.
    func setRunning(_ run: Bool) {
        stateLock.lock()
        running = run
        stateLock.unlock()
    }

    var isRunning: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return running
    }

    /// How many frames have been handed to the layer. A number that stops rising
    /// is a feed that is not moving.
    var framesShown: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return enqueuedFrames
    }

    /// How many times the reader has been started. Zero means it never started.
    var passes: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return completedPasses
    }

    /// True when the feed is waiting for the clock rather than stuck. A still
    /// shot in a variable-frame-rate file can hold one frame for seconds, and
    /// that is content, not a stall.
    var isPacing: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return pacing
    }

    /// How many seconds of clock have passed since the last frame handed over.
    /// A renderer that has stopped taking frames lets this grow even though the
    /// feed itself is healthy — a frozen picture the frame count cannot see.
    var behindClock: Double {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard running, !pacing else { return 0 }
        return max(0, clockNow - lastEnqueuedMedia)
    }

    /// Why the feed gave up, for the log and for the watchdog.
    var failureReason: String? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return lastFailure
    }

    // MARK: - Feeding

    private enum Step {
        case frame(CMSampleBuffer, relative: Double)
        case endOfPass
    }

    private func pump(generation mine: Int) {
        var paused = false

        while true {
            guard isActive(mine) else { return }

            if !isRunning {
                if !paused {
                    paused = true
                    sink?.setClockRunning(false)
                }
                Thread.sleep(forTimeInterval: 0.02)
                continue
            }
            if paused {
                paused = false
                sink?.setClockRunning(true)
            }

            guard let sink else { return }

            if sink.requiresFlushToResumeDecoding {
                sink.flush()
            }

            if output == nil {
                resetPass()
                guard restartReader() else {
                    fail(feeding: mine)
                    return
                }
            }

            switch nextStep() {
            case .endOfPass:
                advancePass()
                let joinStart = CFAbsoluteTimeGetCurrent()
                let restarted = restartReader()
                let cost = CFAbsoluteTimeGetCurrent() - joinStart
                guard restarted else {
                    fail(feeding: mine)
                    return
                }
                logJoin(cost: cost)
                resetPass()
                continue

            case .frame(let sample, let relative):
                if !startedClock {
                    // The renderer's clock starts at zero on the very first frame
                    // of the feed, so this pass's timestamps line up with it.
                    startedClock = true
                    sink.resetClock(to: 0)
                }

                var target = passBase + relative

                // Keep the renderer's queue topped up rather than pushing each
                // frame at the instant it is due. Waiting for a frame's turn and
                // handing it over exactly on time is what makes a picture
                // stutter: the renderer can only show a frame on time if it
                // already has it.
                setPacing(true)
                while true {
                    guard isActive(mine) else { setPacing(false); return }
                    if !isRunning { break }

                    let clock = sink.mediaTime
                    stateLock.lock()
                    clockNow = clock
                    stateLock.unlock()

                    let lead = target - clock
                    if lead <= Self.lookahead {
                        if lead < -0.75 {
                            // The feed fell far behind the clock — a long stall,
                            // a paused display, a slow disk. Move this pass's
                            // start rather than playing the backlog at speed.
                            passBase = clock - relative
                            target = clock
                            stateLock.lock()
                            lastEnqueuedMedia = min(lastEnqueuedMedia, target)
                            stateLock.unlock()
                        }
                        break
                    }
                    Thread.sleep(forTimeInterval: min(max(lead - Self.lookahead, 0.002), 0.02))
                }
                setPacing(false)
                guard isActive(mine) else { return }
                guard isRunning else { continue }

                // Wait for room in the renderer. Waiting is what keeps playback
                // smooth: dropping frames instead would show every hitch as a
                // visible jump.
                var waited = 0.0
                var flushes = 0
                while !sink.isReadyForMoreMediaData {
                    guard isActive(mine) else { return }
                    if !isRunning { break }
                    if sink.requiresFlushToResumeDecoding { sink.flush() }
                    Thread.sleep(forTimeInterval: 0.004)
                    // Keep the clock reading fresh here too: a renderer that has
                    // stopped taking frames is exactly how a picture freezes
                    // while the feed still looks healthy.
                    stateLock.lock()
                    clockNow = sink.mediaTime
                    stateLock.unlock()
                    waited += 0.004
                    if waited >= 1.0 {
                        // A renderer that has refused frames for a whole second
                        // is wedged. A flush asks it to start again rather than
                        // blocking the feed; after a couple of tries the
                        // watchdog takes over.
                        sink.flush()
                        waited = 0
                        flushes += 1
                        if flushes >= 2 { break }
                    }
                }
                guard isActive(mine) else { return }
                guard isRunning else { continue }

                sink.enqueue(retimed(sample, offset: passBase - passFirstPTS))

                stateLock.lock()
                enqueuedFrames += 1
                lastEnqueuedMedia = target
                clockNow = sink.mediaTime
                stateLock.unlock()
            }
        }
    }

    /// Reads the next usable frame of the current pass, or reports that the pass
    /// has ended.
    ///
    /// One sample is always kept in hand, because only the *last* sample of a
    /// pass can be a fake end marker and there is no way to know a sample is the
    /// last without looking past it.
    private func nextStep() -> Step {
        guard let output else { return .endOfPass }

        while true {
            if held == nil {
                held = output.copyNextSampleBuffer()
            }
            guard let sample = held else {
                if reader?.status == .failed {
                    refusedModes.insert(reading)
                }
                held = nil
                return .endOfPass
            }
            held = output.copyNextSampleBuffer()
            let isLastOfPass = held == nil

            let rawPTS = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard rawPTS.isFinite else {
                // A frame with no timestamp cannot be placed on any clock, and
                // handing it to the renderer would only confuse it.
                droppedTimelessSamples += 1
                if droppedTimelessSamples == 1 {
                    PlaybackLog.note("some frames in this file carry no timestamp and are being skipped")
                }
                continue
            }

            if !haveAnchor {
                passFirstPTS = rawPTS
                haveAnchor = true
                longestRelative = 0
                tailDuration = 0
                passLength = 0
            }

            let relative = max(0, rawPTS - passFirstPTS)

            // A container that claims more time than the video it holds ends
            // with one sample stamped far past everything else. Scheduling it
            // would hold the last picture for all the missing seconds on every
            // loop — the unexplainable pause. Loop over the video instead.
            if isLastOfPass, longestRelative > 0, relative - longestRelative >= 1.0 {
                if !loggedFakeEnd {
                    loggedFakeEnd = true
                    PlaybackLog.note(String(format: "this file claims %.1fs but its video ends at %.1fs; looping over the video itself",
                                            max(declaredDuration, relative), longestRelative))
                }
                held = nil
                return .endOfPass
            }

            let duration = CMSampleBufferGetDuration(sample).seconds
            if duration.isFinite, duration > 0, duration < 10 {
                typicalStep = min(typicalStep, duration)
            }
            if relative >= longestRelative {
                longestRelative = relative
                tailDuration = (duration.isFinite && duration > 0 && duration < 10) ? duration : 0
            }

            // How long this pass lasts: measured from the samples, never from the
            // header, which is exactly what makes the loop seamless.
            passLength = longestRelative + max(tailDuration, typicalStep)
            if passLength < 0.05 { passLength = declaredDuration }

            return .frame(sample, relative: relative)
        }
    }

    /// Adds the pass that just ended to the running media clock.
    private func advancePass() {
        guard haveAnchor else { return }
        passBase += max(passLength, 1.0 / 30.0)
    }

    private func resetPass() {
        held = nil
        passFirstPTS = 0
        passLength = 0
        longestRelative = 0
        tailDuration = 0
        haveAnchor = false
    }

    private func setPacing(_ value: Bool) {
        stateLock.lock()
        pacing = value
        stateLock.unlock()
    }

    private func isActive(_ mine: Int) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return !disposed && generation == mine
    }

    /// One line per loop, at most one every thirty seconds, recording what the
    /// join cost. A fast join is invisible; a slow one is the pause itself.
    private func logJoin(cost: CFAbsoluteTime) {
        let now = CFAbsoluteTimeGetCurrent()
        guard lastJoinLog == 0 || now - lastJoinLog > 30 else { return }
        lastJoinLog = now
        let millis = Int((cost * 1000).rounded())
        PlaybackLog.note(String(format: "loop join at %.1fs, reader restarted in %d ms",
                                passBase, millis))
    }

    // MARK: - Re-timing

    /// Shifts every timestamp in `sample` by `offset` seconds, so a loop's frames
    /// continue the previous pass's clock instead of restarting it. The sample
    /// data itself is shared, not copied.
    private func retimed(_ sample: CMSampleBuffer, offset: Double) -> CMSampleBuffer {
        guard offset != 0, offset.isFinite else { return sample }

        var count = CMItemCount(0)
        guard CMSampleBufferGetSampleTimingInfoArray(sample,
                                                     entryCount: 0,
                                                     arrayToFill: nil,
                                                     entriesNeededOut: &count) == noErr,
              count > 0 else { return sample }
        let entryCount = count

        var timings = [CMSampleTimingInfo](repeating: CMSampleTimingInfo(),
                                           count: Int(entryCount))
        guard CMSampleBufferGetSampleTimingInfoArray(sample,
                                                     entryCount: entryCount,
                                                     arrayToFill: &timings,
                                                     entriesNeededOut: &count) == noErr else {
            return sample
        }

        let shift = CMTime(seconds: offset, preferredTimescale: 90_000)
        for index in timings.indices {
            if timings[index].presentationTimeStamp.isValid {
                timings[index].presentationTimeStamp = timings[index].presentationTimeStamp + shift
            }
            if timings[index].decodeTimeStamp.isValid {
                timings[index].decodeTimeStamp = timings[index].decodeTimeStamp + shift
            }
        }

        var copy: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault,
                                                           sampleBuffer: sample,
                                                           sampleTimingEntryCount: entryCount,
                                                           sampleTimingArray: &timings,
                                                           sampleBufferOut: &copy)
        guard status == noErr, let copy else { return sample }
        return copy
    }

    // MARK: - Reader

    /// Builds a reader for the top of the file, trying the cheapest reading
    /// first and falling back to one that has to decode.
    ///
    /// A mode the file has refused once is not tried again on later loops, so a
    /// bad file costs one failed attempt rather than one per loop.
    @discardableResult
    private func restartReader() -> Bool {
        reader?.cancelReading()
        reader = nil
        output = nil

        guard let asset else {
            lastFailure = "the movie could not be opened"
            return false
        }
        guard let track else {
            lastFailure = "the movie has no video track"
            return false
        }

        var order: [Reading] = [reading]
        for candidate in [Reading.renderNative, .renderBGRA, .passthrough, .decoded] where !order.contains(candidate) {
            order.append(candidate)
        }
        if composition == nil {
            order.removeAll { $0 == .renderNative || $0 == .renderBGRA }
        }

        for mode in order where !refusedModes.contains(mode) {
            if let made = makeReader(asset: asset, track: track, mode: mode) {
                reader = made.reader
                output = made.output
                reading = mode
                // This reading works, so an earlier attempt's complaint is no
                // longer the truth about this file.
                lastFailure = nil
                if composition != nil, mode == .passthrough, !loggedCompositionFallback {
                    loggedCompositionFallback = true
                    PlaybackLog.note("the composition would not run on this file, so it plays at its own resolution and frame rate")
                }
                stateLock.lock()
                completedPasses += 1
                stateLock.unlock()
                return true
            }
        }

        if lastFailure == nil {
            lastFailure = "the file could not be read"
        }
        return false
    }

    private func makeReader(asset: AVURLAsset,
                            track: AVAssetTrack,
                            mode: Reading) -> (reader: AVAssetReader, output: AVAssetReaderOutput)? {
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            lastFailure = "the reader would not open the file: \(error.localizedDescription)"
            return nil
        }

        let output: AVAssetReaderOutput
        switch mode {
        case .renderNative, .renderBGRA:
            guard let composition else { return nil }
            // `nil` asks for the composition's own pixel format, which is the one
            // the hardware decoder already produces and therefore the cheapest.
            // BGRA is the format to fall back to when that is refused.
            let settings = mode == .renderNative ? nil : Self.uncompressedSettings
            let rendered = AVAssetReaderVideoCompositionOutput(
                videoTracks: [track],
                videoSettings: settings)
            rendered.videoComposition = composition
            rendered.alwaysCopiesSampleData = false
            guard reader.canAdd(rendered) else {
                lastFailure = "the composition would not take this track"
                refusedModes.insert(mode)
                return nil
            }
            reader.add(rendered)
            output = rendered

        case .passthrough:
            let stored = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            stored.alwaysCopiesSampleData = false
            guard reader.canAdd(stored) else {
                lastFailure = "the reader would not take the video track as stored"
                refusedModes.insert(mode)
                return nil
            }
            reader.add(stored)
            output = stored

        case .decoded:
            let decoded = AVAssetReaderTrackOutput(track: track,
                                                   outputSettings: Self.uncompressedSettings)
            decoded.alwaysCopiesSampleData = false
            guard reader.canAdd(decoded) else {
                lastFailure = "the reader would not decode the video into frames"
                refusedModes.insert(mode)
                return nil
            }
            reader.add(decoded)
            output = decoded
        }

        guard reader.startReading() else {
            lastFailure = "the reader did not start: \(reader.error?.localizedDescription ?? "no reason given")"
            refusedModes.insert(mode)
            reader.cancelReading()
            return nil
        }
        return (reader, output)
    }

    /// What the sink can take.
    private static let uncompressedSettings: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    ]

    // MARK: - Failure

    private func fail(feeding mine: Int) {
        let reason = lastFailure ?? "the file could not be read"

        stateLock.lock()
        guard generation == mine, !reportedFailure else {
            stateLock.unlock()
            return
        }
        reportedFailure = true
        lastFailure = reason
        let handler = failureHandler
        stateLock.unlock()

        PlaybackLog.note("frame feed stopped: \(reason)")
        if let handler {
            DispatchQueue.main.async { handler(reason) }
        }
    }
}
