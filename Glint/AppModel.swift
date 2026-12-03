import AppKit
import Combine
import Foundation
import ServiceManagement
import SwiftUI

/// The app's brain: owns the store, the displays, the power monitor, the importer
/// and the wallpaper engine, and keeps them all in step.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    enum StatusTone {
        case live
        case paused
        case empty
    }

    let store: LibraryStore
    let displays: DisplayManager
    let power: PowerMonitor
    let importer: ImportService
    let sponsors: SponsorService
    let tools: ToolInstaller
    let updates = UpdateService()
    let engine = WallpaperController()

    @Published var toast: Toast?
    @Published private(set) var pauseReason: String?
    /// Set when Glint should offer to install yt-dlp, at launch or from Settings.
    @Published var showsYtDlpPrompt = false

    private var cancellables: Set<AnyCancellable> = []
    private var syncTask: Task<Void, Never>?
    private var started = false
    private var activityToken: NSObjectProtocol?

    private init() {
        store = LibraryStore()
        displays = DisplayManager()
        power = PowerMonitor()
        importer = ImportService(store: store)
        sponsors = SponsorService()
        tools = ToolInstaller()
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        power.setBatteryMonitoring(store.settings.pauseOnBattery)
        refreshLoginItem()
        store.removeOrphanedFiles()
        offerYtDlpIfMissing()
        observe()
        syncNow()
        updates.startAutomaticChecks(enabled: store.settings.checkForUpdates)
    }

    /// Settings calls this when the automatic-check switch changes.
    func setAutomaticUpdateChecks(_ enabled: Bool) {
        store.settings.checkForUpdates = enabled
        updates.startAutomaticChecks(enabled: enabled)
    }

    func shutdown() {
        engine.stopAll()
        store.saveNow()
        updateBackgroundActivity(playing: false)
    }

    /// Keeps macOS from treating Glint as a background app while it is drawing
    /// the desktop.
    ///
    /// The polite-looking option, `.userInitiatedAllowingIdleSystemSleep`,
    /// registers **no** system assertion at all on this Mac — checked with
    /// `pmset -g assertions`, where it appears nowhere, while `.userInitiated`
    /// shows up as `PreventUserIdleSystemSleep`. Without an assertion the app is
    /// free to be throttled in the background, and a throttled decoder is a
    /// frozen picture that still reports `playing`.
    ///
    /// It is taken only while the wallpapers are actually playing, so pausing
    /// them (or the display going to sleep) lets the Mac sleep as usual.
    private func updateBackgroundActivity(playing: Bool) {
        if playing {
            guard activityToken == nil else { return }
            activityToken = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated],
                reason: "Playing live wallpapers")
        } else if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
            activityToken = nil
        }
    }

    private func observe() {
        store.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.scheduleSync() }
            }
            .store(in: &cancellables)

        displays.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.scheduleSync() }
            }
            .store(in: &cancellables)

        power.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.scheduleSync() }
            }
            .store(in: &cancellables)

        tools.$phase
            .removeDuplicates()
            .sink { [weak self] phase in
                guard case .finished = phase else { return }
                DispatchQueue.main.async {
                    self?.showToast(.success, "YouTube support is ready",
                                     "yt-dlp is installed. Paste a link in Add → YouTube.")
                }
            }
            .store(in: &cancellables)
    }

    private func scheduleSync() {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard !Task.isCancelled else { return }
            self?.syncNow()
        }
    }

    func syncNow() {
        if store.enabled {
            pauseReason = power.pauseReason(settings: store.settings)
        } else {
            pauseReason = nil
        }
        let isPaused = !store.enabled || pauseReason != nil
        updateBackgroundActivity(playing: !isPaused)

        var specs: [WallpaperController.Spec] = []
        for display in displays.displays {
            guard let itemID = store.effectiveItemID(for: display.id),
                  let item = store.item(withID: itemID),
                  let url = store.existingFileURL(for: item) else { continue }
            specs.append(WallpaperController.Spec(display: display,
                                                  item: item,
                                                  url: url,
                                                  settings: store.effectiveSettings(for: display.id)))
        }

        engine.sync(specs: specs,
                    paused: isPaused,
                    pauseWhenHidden: store.settings.pauseWhenDesktopHidden)
    }

    // MARK: - Actions

    func setEnabled(_ enabled: Bool) {
        if enabled {
            // Resume means resume: clear a stale sleep or lock flag on the way.
            power.forceResume()
        }
        store.enabled = enabled
        syncNow()
        if enabled {
            showToast(.success, "Wallpapers running")
        } else {
            showToast(.info, "Wallpapers paused", "Your desktop is still yours.")
        }
    }

    func toggleEnabled() {
        setEnabled(!store.enabled)
    }

    func apply(_ item: WallpaperItem, to displayID: String?) {
        if let displayID {
            store.setItem(item.id, for: displayID)
            showToast(.success, "Set on \(displayName(for: displayID))", item.title)
        } else {
            store.applyToEveryDisplay(item.id)
            showToast(.success, "Set on every display", item.title)
        }
        syncNow()
    }

    func followGlobal(for displayID: String) {
        store.followGlobal(displayID)
        showToast(.info, "\(displayName(for: displayID)) follows all displays")
        syncNow()
    }

    func setPlayback(_ settings: PlaybackSettings?, for displayID: String) {
        store.setPlayback(settings, for: displayID)
        syncNow()
    }

    func setDefaultPlayback(_ settings: PlaybackSettings) {
        store.settings.defaultPlayback = settings
        syncNow()
    }

    /// Battery polling is only started while the switch is on.
    func setPauseOnBattery(_ value: Bool) {
        store.settings.pauseOnBattery = value
        power.setBatteryMonitoring(value)
        syncNow()
    }

    func remove(_ item: WallpaperItem) {
        store.remove(item)
        showToast(.info, "Removed \(item.title)")
        syncNow()
    }

    func rename(_ item: WallpaperItem, to title: String) {
        store.rename(item, to: title)
        syncNow()
    }

    // MARK: - Importing

    func importFiles(_ urls: [URL]) {
        let supported = urls.filter { importer.isSupported($0) }
        guard !supported.isEmpty else {
            showToast(.error, "Nothing to import", "Drop a movie file or an animated GIF.")
            return
        }
        Task {
            for url in supported {
                do {
                    let item = try await importer.importFile(url)
                    store.add(item)
                    showToast(.success, "Added \(item.title)", item.detailLine)
                } catch {
                    showToast(.error, "Could not import \(url.lastPathComponent)",
                                error.localizedDescription)
                }
            }
            syncNow()
        }
    }

    func importLink(_ raw: String) {
        Task {
            do {
                let item = try await importer.importLink(raw)
                store.add(item)
                showToast(.success, "Added from YouTube", item.title)
            } catch {
                showToast(.error, "YouTube import failed", error.localizedDescription)
            }
            syncNow()
        }
    }

    // MARK: - Login item

    func setLaunchAtLogin(_ value: Bool) {
        store.settings.launchAtLogin = value
        do {
            if value {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            showToast(.error, "Could not change the login item", error.localizedDescription)
        }
    }

    private func refreshLoginItem() {
        let status = SMAppService.mainApp.status
        store.settings.launchAtLogin = (status == .enabled)
    }

    // MARK: - yt-dlp

    /// At launch Glint checks for yt-dlp itself and offers to install it, so a
    /// YouTube link never fails with a command nobody can be expected to know.
    private func offerYtDlpIfMissing() {
        tools.refreshStatus()
        guard !tools.ytDlpInstalled else { return }
        guard !store.settings.ytDlpPromptDismissed else { return }
        guard !showsYtDlpPrompt else { return }

        // Let the window finish appearing before the sheet slides over it.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let self else { return }
            guard !self.tools.ytDlpInstalled,
                  !self.store.settings.ytDlpPromptDismissed,
                  !self.showsYtDlpPrompt else { return }
            self.showsYtDlpPrompt = true
        }
    }

    func presentYtDlpPrompt() {
        tools.refreshStatus()
        tools.reset()
        showsYtDlpPrompt = true
    }

    func dismissYtDlpPrompt(dontAskAgain: Bool) {
        showsYtDlpPrompt = false
        if dontAskAgain {
            store.settings.ytDlpPromptDismissed = true
        }
    }

    /// Settings exposes this as "Ask me to install it at launch".
    func allowYtDlpPromptAtLaunch(_ allowed: Bool) {
        store.settings.ytDlpPromptDismissed = !allowed
    }

    // MARK: - Lookups used by the UI

    func displayName(for displayID: String) -> String {
        displays.display(withID: displayID)?.shortName ?? "this display"
    }

    func resolvedItem(for displayID: String?) -> WallpaperItem? {
        let id = displayID ?? displays.mainDisplay?.id
        guard let id else { return nil }
        return store.item(withID: store.effectiveItemID(for: id))
    }

    func isShowing(_ item: WallpaperItem, on displayID: String) -> Bool {
        store.effectiveItemID(for: displayID) == item.id
    }

    func isShowingSomewhere(_ item: WallpaperItem) -> Bool {
        displays.displays.contains { store.effectiveItemID(for: $0.id) == item.id }
    }

    var activeDisplayCount: Int {
        displays.displays.filter { store.effectiveItemID(for: $0.id) != nil }.count
    }

    var statusText: String {
        if !store.enabled { return "Paused" }
        if let pauseReason { return "Paused · \(pauseReason)" }
        if store.items.isEmpty { return "Add a wallpaper" }
        let count = activeDisplayCount
        return count == 1 ? "Live on 1 display" : "Live on \(count) displays"
    }

    var statusTone: StatusTone {
        if !store.enabled || pauseReason != nil { return .paused }
        if store.items.isEmpty { return .empty }
        return .live
    }

    // MARK: - Toasts

    func showToast(_ kind: Toast.Kind, _ title: String, _ message: String? = nil) {
        let toast = Toast(kind: kind, title: title, message: message)
        withAnimation(Theme.quick) {
            self.toast = toast
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_200_000_000)
            guard let self, self.toast?.id == toast.id else { return }
            withAnimation(Theme.quick) {
                self.toast = nil
            }
        }
    }
}
