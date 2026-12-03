import AppKit
import Combine
import Foundation

/// Knows when the wallpapers should stop decoding: display asleep, screen
/// locked, Low Power Mode, or (optionally) running on battery.
@MainActor
final class PowerMonitor: NSObject, ObservableObject {
    @Published private(set) var displayAsleep = false
    @Published private(set) var sessionLocked = false
    @Published private(set) var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published private(set) var onBattery = false

    private var batteryTask: Task<Void, Never>?

    override init() {
        super.init()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(screensSlept),
                              name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensWoke),
                              name: NSWorkspace.screensDidWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(systemSlept),
                              name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(screensWoke),
                              name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(locked),
                              name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(unlocked),
                              name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(powerStateChanged),
                           name: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil)
    }

    deinit {
        batteryTask?.cancel()
    }

    @objc private func screensSlept() {
        displayAsleep = true
    }

    @objc private func screensWoke() {
        displayAsleep = false
    }

    @objc private func systemSlept() {
        displayAsleep = true
    }

    @objc private func locked() {
        sessionLocked = true
    }

    @objc private func unlocked() {
        sessionLocked = false
    }

    @objc private func powerStateChanged() {
        lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    /// Called by the app when the "pause on battery" switch changes.
    func setBatteryMonitoring(_ enabled: Bool) {
        if enabled {
            startBatteryPolling()
        } else {
            batteryTask?.cancel()
            batteryTask = nil
            if onBattery {
                onBattery = false
            }
        }
    }

    private func startBatteryPolling() {
        guard batteryTask == nil else { return }
        batteryTask = Task { [weak self] in
            while !Task.isCancelled {
                let value = await Self.readsOnBattery()
                guard let self else { return }
                if Task.isCancelled { return }
                if self.onBattery != value {
                    self.onBattery = value
                }
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
            }
        }
    }

    private static func readsOnBattery() async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
                process.arguments = ["-g", "batt"]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: false)
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let text = String(data: data, encoding: .utf8) ?? ""
                continuation.resume(returning: text.contains("Battery Power"))
            }
        }
    }

    /// Called when the person presses Resume. A sleep or lock notification that
    /// arrived and never got its counterpart must not keep the wallpaper paused.
    func forceResume() {
        if displayAsleep {
            displayAsleep = false
        }
        if sessionLocked {
            sessionLocked = false
        }
        powerStateChanged()
    }

    func shouldPause(settings: AppSettings) -> Bool {
        if displayAsleep || sessionLocked { return true }
        if settings.pauseInLowPowerMode && lowPowerMode { return true }
        if settings.pauseOnBattery && onBattery { return true }
        return false
    }

    func pauseReason(settings: AppSettings) -> String? {
        if displayAsleep { return "Display asleep" }
        if sessionLocked { return "Screen locked" }
        if settings.pauseInLowPowerMode && lowPowerMode { return "Low Power Mode" }
        if settings.pauseOnBattery && onBattery { return "On battery" }
        return nil
    }
}
