import AppKit
import CoreGraphics

/// A wallpaper window. It is borderless, sits at the desktop level (above the
/// system wallpaper, below every app window and below the desktop icons) and
/// ignores the mouse completely. That is why a video wallpaper can never be
/// paused and never shows any playback controls: the window cannot be clicked and
/// contains nothing but a video layer.
final class WallpaperWindow: NSWindow {
    init(frame: CGRect) {
        super.init(contentRect: frame,
                   styleMask: [.borderless],
                   backing: .buffered,
                   defer: false)

        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        ignoresMouseEvents = true
        isMovable = false
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        // Above the system wallpaper, directly below the desktop icons. On this
        // system the desktop sits at -2147483623 and the icons at -2147483603.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Wallpaper windows must never be nudged by the menu bar or the Dock.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
