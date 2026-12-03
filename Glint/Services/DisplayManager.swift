import AppKit
import Combine
import CoreGraphics
import Foundation

/// Watches the displays that are plugged in and publishes a stable description
/// of each one. Display ids come from CoreGraphics, so a monitor keeps the
/// wallpaper it was given when it is unplugged and plugged back in.
@MainActor
final class DisplayManager: NSObject, ObservableObject {
    @Published private(set) var displays: [DisplayInfo] = []

    override init() {
        super.init()
        refresh()
        NotificationCenter.default.addObserver(self,
                                              selector: #selector(screensChanged),
                                              name: NSApplication.didChangeScreenParametersNotification,
                                              object: nil)
    }

    @objc private func screensChanged() {
        refresh()
    }

    func refresh() {
        var infos: [DisplayInfo] = []
        for screen in NSScreen.screens {
            let displayID = Self.displayID(of: screen)
            let isMain = CGDisplayIsMain(displayID) != 0
            let scale = screen.backingScaleFactor
            infos.append(DisplayInfo(id: Self.key(for: displayID),
                                     displayID: displayID,
                                     name: screen.localizedName + (isMain ? " (Main)" : ""),
                                     frame: screen.frame,
                                     isMain: isMain,
                                     isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
                                     scale: scale,
                                     pixelSize: CGSize(width: screen.frame.width * scale,
                                                       height: screen.frame.height * scale)))
        }
        infos.sort { lhs, rhs in
            if lhs.frame.minX == rhs.frame.minX {
                return lhs.frame.minY < rhs.frame.minY
            }
            return lhs.frame.minX < rhs.frame.minX
        }
        if infos != displays {
            displays = infos
        }
    }

    var mainDisplay: DisplayInfo? {
        displays.first { $0.isMain } ?? displays.first
    }

    func display(withID id: String) -> DisplayInfo? {
        displays.first { $0.id == id }
    }

    static func key(for displayID: UInt32) -> String {
        "did-\(displayID)"
    }

    static func displayID(of screen: NSScreen) -> UInt32 {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.uint32Value
        }
        return 0
    }
}
