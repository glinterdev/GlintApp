import AppKit
import Foundation

/// Owns one `DisplaySurface` per display and keeps them in step with the
/// library. Nothing is created for a display without a wallpaper, players are
/// torn down when a display loses its assignment, and a single `paused` flag
/// stops every decoder at once (sleep, lock, Low Power Mode, battery).
@MainActor
final class WallpaperController {
    struct Spec {
        var display: DisplayInfo
        var item: WallpaperItem
        var url: URL
        var settings: PlaybackSettings
    }

    private var surfaces: [String: DisplaySurface] = [:]
    private var observers: [String: NSObjectProtocol] = [:]
    private var paused = false
    private var pauseWhenHidden = false
    private var watchdog: Task<Void, Never>?

    var displayCount: Int {
        surfaces.count
    }

    init() {
        // A stalled player would leave a frozen frame on the desktop, so every
        // second anything that should be playing is checked. Checking this
        // often matters: a renderer hiccup should be caught before it is noticed.
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled, !self.paused else { continue }
                for surface in self.surfaces.values {
                    surface.reassertPlayback()
                }
            }
        }
    }

    func sync(specs: [Spec], paused: Bool, pauseWhenHidden: Bool) {
        self.paused = paused
        self.pauseWhenHidden = pauseWhenHidden

        var wanted: [String: Spec] = [:]
        for spec in specs {
            wanted[spec.display.id] = spec
        }

        let removedKeys = surfaces.keys.filter { wanted[$0] == nil }
        for key in removedKeys {
            surfaces[key]?.close()
            surfaces[key] = nil
            if let observer = observers[key] {
                NotificationCenter.default.removeObserver(observer)
                observers[key] = nil
            }
        }

        for spec in specs {
            let surface: DisplaySurface
            if let existing = surfaces[spec.display.id] {
                existing.move(to: spec.display)
                surface = existing
            } else {
                let created = DisplaySurface(display: spec.display)
                surfaces[spec.display.id] = created
                observeOcclusion(for: created)
                surface = created
            }
            surface.show(item: spec.item, url: spec.url, settings: spec.settings)
            surface.setShouldPlay(!paused)
            surface.setOccluded(pauseWhenHidden && isHidden(surface))
        }
    }

    func setPaused(_ value: Bool) {
        guard paused != value else { return }
        paused = value
        for surface in surfaces.values {
            surface.setShouldPlay(!value)
        }
    }

    func raiseAll() {
        for surface in surfaces.values {
            surface.raise()
        }
    }

    func stopAll() {
        for surface in surfaces.values {
            surface.close()
        }
        surfaces.removeAll()
        for observer in observers.values {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
    }

    // MARK: - Occlusion

    /// When the desktop is completely covered by other windows the wallpaper is
    /// invisible, so its decoder is paused. This is opt-in, because some window
    /// managers keep the desktop hidden from the occlusion check.
    private func observeOcclusion(for surface: DisplaySurface) {
        let key = surface.display.id
        guard observers[key] == nil else { return }
        let observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                              object: surface.windowForOcclusion,
                                                              queue: .main) { [weak self, weak surface] _ in
            guard let self, let surface else { return }
            Task { @MainActor in
                surface.setOccluded(self.pauseWhenHidden && self.isHidden(surface))
            }
        }
        observers[key] = observer
    }

    private func isHidden(_ surface: DisplaySurface) -> Bool {
        let window = surface.windowForOcclusion
        guard window.isVisible else { return true }
        let state = window.occlusionState
        if state.isEmpty {
            // The system has not reported anything yet; assume it is on screen.
            return false
        }
        return !state.contains(.visible)
    }
}
