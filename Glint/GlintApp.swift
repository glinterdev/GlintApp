import AppKit
import SwiftUI

@main
struct GlintApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1140, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) { }
            CommandMenu("Wallpaper") {
                Button("Pause or Resume") {
                    AppModel.shared.toggleEnabled()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Button("Resync displays") {
                    AppModel.shared.syncNow()
                }
                .keyboardShortcut("r", modifiers: [.command])

                Divider()

                Button("Show Glint") {
                    NSApp.activate(ignoringOtherApps: true)
                    for window in NSApp.windows where window.canBecomeMain {
                        window.makeKeyAndOrderFront(nil)
                    }
                }
            }
        }

        MenuBarExtra("Glint", systemImage: "sparkles.tv") {
            MenuBarPanel()
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Holds the single-instance lock open for the life of the process.
    private var instanceLock: FileHandle?

    /// Only one Glint may run at a time.
    ///
    /// Two copies each put their own borderless window at the desktop level for
    /// every display, so one sits on top of the other, both decode the same
    /// file, and the compositor stops handing frames to the one underneath —
    /// which looks exactly like the wallpaper freezing. Any second copy hands
    /// over to the first one and quits.
    private var lockPath: String {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("Glint/instance.lock").path
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard claimSingleInstance() else {
            // Bring the copy that already owns the desktop to the front, then go.
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.local.Glint")
                .first { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }?
                .activate()
            NSApp.terminate(nil)
            return
        }
    }

    /// Writes this process's id to the lock file and keeps it open for the life
    /// of the app. Returns `false` when another live Glint holds it.
    private func claimSingleInstance() -> Bool {
        let url = URL(fileURLWithPath: lockPath)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)

        if !FileManager.default.fileExists(atPath: lockPath) {
            try? Data().write(to: url)
        }

        guard let handle = try? FileHandle(forUpdating: url) else { return true }

        // `flock` is released by the kernel when a process dies, so a lock left
        // behind by a crashed or force-quit copy never blocks a real launch.
        guard flock(handle.fileDescriptor, LOCK_EX | LOCK_NB) == 0 else {
            try? handle.close()
            return false
        }

        instanceLock = handle
        let pid = String(ProcessInfo.processInfo.processIdentifier) + "\n"
        try? handle.truncate(atOffset: 0)
        try? handle.write(contentsOf: Data(pid.utf8))
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppModel.shared.start()
        NSApp.setActivationPolicy(.regular)
        // The icon is never overridden at runtime. Setting
        // `NSApp.applicationIconImage` drew a different picture in the Dock
        // than the bundle icon Finder shows for the closed app; letting macOS
        // use the bundle's own icon means both are the same, in every
        // appearance, and the system composites it the same way in each place.
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Closing the window leaves the wallpaper running; the menu bar brings it back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NSApp.activate(ignoringOtherApps: true)
            for window in sender.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }
}
