import AppKit
import SwiftUI

/// The menu bar menu: the quickest way to pause the desktop or get back to the app.
struct MenuBarPanel: View {
    @ObservedObject private var model = AppModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(model.store.enabled ? "Pause wallpaper" : "Resume wallpaper") {
            model.setEnabled(!model.store.enabled)
        }

        Text(model.statusText)

        if let item = model.store.featuredItem {
            Button("Now showing: \(item.title)") {
                open()
            }
        }

        Divider()

        Button("Open Glint") {
            open()
        }

        Button("Displays") {
            open()
        }

        Divider()

        Button("Quit Glint") {
            NSApp.terminate(nil)
        }
    }

    private func open() {
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}
