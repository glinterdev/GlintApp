import AVFoundation
import AppKit
import SwiftUI

/// A looping, muted preview of a wallpaper. Only ever used in the app's own
/// window, never on the desktop - the desktop uses `WallpaperSurfaceView`.
struct VideoPreview: NSViewRepresentable {
    let url: URL
    var muted: Bool = true
    var gravity: AVLayerVideoGravity = .resizeAspectFill

    func makeNSView(context: Context) -> PreviewSurface {
        PreviewSurface()
    }

    func updateNSView(_ nsView: PreviewSurface, context: Context) {
        nsView.configure(url: url, muted: muted, gravity: gravity)
    }

    static func dismantleNSView(_ nsView: PreviewSurface, coordinator: ()) {
        nsView.stop()
    }
}

final class PreviewSurface: NSView {
    private let playerLayer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var currentURL: URL?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        let root = CALayer()
        root.backgroundColor = NSColor.black.cgColor
        layer = root
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = NSColor.black.cgColor
        root.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("PreviewSurface is created in code only")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    func configure(url: URL, muted: Bool, gravity: AVLayerVideoGravity) {
        playerLayer.videoGravity = gravity

        if currentURL == url {
            player?.isMuted = muted
            if let player, player.rate == 0 {
                player.play()
            }
            return
        }

        currentURL = url
        looper = nil
        player?.pause()

        let item = AVPlayerItem(url: url)
        let queue = AVQueuePlayer()
        queue.isMuted = muted
        queue.volume = 0
        let looper = AVPlayerLooper(player: queue, templateItem: item)

        player = queue
        self.looper = looper
        playerLayer.player = queue
        queue.play()
    }

    func stop() {
        player?.pause()
        looper = nil
        player = nil
        playerLayer.player = nil
        currentURL = nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            player?.pause()
        } else if let player, player.rate == 0 {
            player.play()
        }
    }
}
