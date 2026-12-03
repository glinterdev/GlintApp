import AppKit
import Combine
import Foundation

/// Everything the user has imported, plus which display shows what.
/// State lives in `~/Library/Application Support/Glint`:
///   - `Library/` holds the actual movies
///   - `Thumbnails/` holds small JPEG previews
///   - `state.json` holds the library, assignments and settings
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var items: [WallpaperItem] = []
    @Published private(set) var assignments: [String: DisplayAssignment] = [:]
    @Published var settings: AppSettings = AppSettings() {
        didSet { scheduleSave() }
    }
    /// Master switch: the wallpapers on the desktop can be paused without
    /// removing anything from the library. A pause lasts for this session only,
    /// so a desktop that was paused yesterday is live again after a relaunch.
    @Published var enabled: Bool = true {
        didSet { scheduleSave() }
    }

    let rootURL: URL
    let libraryURL: URL
    let thumbnailsURL: URL

    private let stateURL: URL
    private var imageCache: [UUID: NSImage] = [:]
    private var saveTask: Task<Void, Never>?

    init() {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil,
                                                 create: true))
            ?? URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        rootURL = base.appendingPathComponent("Glint", isDirectory: true)
        libraryURL = rootURL.appendingPathComponent("Library", isDirectory: true)
        thumbnailsURL = rootURL.appendingPathComponent("Thumbnails", isDirectory: true)
        stateURL = rootURL.appendingPathComponent("state.json", isDirectory: false)
        migrateFromPreviousName(in: base)
        createDirectories()
        load()
    }

    /// The app used to be called Drift. An existing library, its assignments and
    /// the saved sponsorships are moved across once, so the rename costs nobody
    /// their wallpapers.
    private func migrateFromPreviousName(in base: URL) {
        let manager = FileManager.default
        let previous = base.appendingPathComponent("Drift", isDirectory: true)
        guard manager.fileExists(atPath: previous.path),
              !manager.fileExists(atPath: rootURL.path) else { return }
        try? manager.moveItem(at: previous, to: rootURL)
    }

    // MARK: - Files

    func fileURL(for item: WallpaperItem) -> URL {
        libraryURL.appendingPathComponent(item.fileName)
    }

    func existingFileURL(for item: WallpaperItem) -> URL? {
        let url = fileURL(for: item)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func thumbnailURL(for item: WallpaperItem) -> URL? {
        guard let name = item.thumbnailName else { return nil }
        let url = thumbnailsURL.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func thumbnailImage(for item: WallpaperItem) -> NSImage? {
        if let cached = imageCache[item.id] { return cached }
        guard let url = thumbnailURL(for: item), let image = NSImage(contentsOf: url) else { return nil }
        imageCache[item.id] = image
        return image
    }

    /// The wallpaper the app itself shows behind its own windows.
    var featuredItem: WallpaperItem? {
        item(withID: settings.globalItemID) ?? items.first
    }

    // MARK: - Items

    func item(withID id: UUID?) -> WallpaperItem? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    func add(_ item: WallpaperItem) {
        items.insert(item, at: 0)
        if settings.globalItemID == nil {
            settings.globalItemID = item.id
        }
        // A brand new wallpaper is what most people want to see straight away.
        if items.count == 1 {
            settings.globalItemID = item.id
        }
        scheduleSave()
    }

    func rename(_ item: WallpaperItem, to title: String) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        items[index].title = trimmed
        scheduleSave()
    }

    func remove(_ item: WallpaperItem) {
        let affected = assignments.filter { $0.value.itemID == item.id }.map { $0.key }
        for key in affected {
            var assignment = assignment(for: key)
            assignment.itemID = nil
            assignment.followsGlobal = true
            assignments[key] = assignment
        }
        if settings.globalItemID == item.id {
            settings.globalItemID = items.first(where: { $0.id != item.id })?.id
        }
        items.removeAll { $0.id == item.id }
        imageCache[item.id] = nil
        try? FileManager.default.removeItem(at: fileURL(for: item))
        if let thumbnail = thumbnailURL(for: item) {
            try? FileManager.default.removeItem(at: thumbnail)
        }
        scheduleSave()
    }

    // MARK: - Assignments

    func assignment(for displayID: String) -> DisplayAssignment {
        assignments[displayID] ?? DisplayAssignment()
    }

    func effectiveItemID(for displayID: String) -> UUID? {
        let assignment = assignment(for: displayID)
        if assignment.followsGlobal {
            return settings.globalItemID
        }
        return assignment.itemID ?? settings.globalItemID
    }

    func effectiveSettings(for displayID: String) -> PlaybackSettings {
        assignment(for: displayID).settings ?? settings.defaultPlayback
    }

    func setItem(_ id: UUID?, for displayID: String) {
        var assignment = assignment(for: displayID)
        assignment.followsGlobal = false
        assignment.itemID = id
        assignments[displayID] = assignment
        scheduleSave()
    }

    func followGlobal(_ displayID: String) {
        var assignment = assignment(for: displayID)
        assignment.followsGlobal = true
        assignment.itemID = nil
        assignments[displayID] = assignment
        scheduleSave()
    }

    func setPlayback(_ playback: PlaybackSettings?, for displayID: String) {
        var assignment = assignment(for: displayID)
        assignment.settings = playback
        assignments[displayID] = assignment
        scheduleSave()
    }

    func applyToEveryDisplay(_ id: UUID?) {
        settings.globalItemID = id
        for key in assignments.keys {
            assignments[key]?.followsGlobal = true
            assignments[key]?.itemID = nil
        }
        scheduleSave()
    }

    func pruneAssignments(keeping displayIDs: Set<String>) {
        let stale = assignments.keys.filter { !displayIDs.contains($0) }
        guard !stale.isEmpty else { return }
        for key in stale {
            assignments[key] = nil
        }
        scheduleSave()
    }

    func libraryByteSize() -> Int64 {
        items.reduce(Int64(0)) { $0 + $1.byteSize }
    }

    var librarySizeLabel: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: libraryByteSize())
    }

    var itemCountLabel: String {
        items.count == 1 ? "1 wallpaper" : "\(items.count) wallpapers"
    }

    /// Copies in the library folder that no item points at are leftovers from a
    /// failed or replaced import, and they can be gigabytes. They are removed on
    /// launch, never one that an import is still writing.
    func removeOrphanedFiles() {
        let referenced = Set(items.map { $0.fileName })
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: libraryURL,
            includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-900)

        for url in contents where !referenced.contains(url.lastPathComponent) {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            guard modified < cutoff else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Persistence

    private struct PersistedState: Codable {
        var items: [WallpaperItem]
        var assignments: [String: DisplayAssignment]
        var settings: AppSettings
    }

    private func createDirectories() {
        let manager = FileManager.default
        for url in [rootURL, libraryURL, thumbnailsURL] {
            try? manager.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: stateURL) else { return }
        guard let state = try? JSONDecoder().decode(PersistedState.self, from: data) else { return }
        items = state.items
        assignments = state.assignments
        settings = state.settings
        // `enabled` is deliberately not restored: pausing is a per-session
        // action, and a wallpaper app should be alive when it opens.
        enabled = true
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        let state = PersistedState(items: items,
                                  assignments: assignments,
                                  settings: settings)
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }
}
