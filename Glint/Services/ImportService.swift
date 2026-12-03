import AppKit
import AVFoundation
import Foundation

enum ImportFailure: LocalizedError {
    case unreadable
    case unsupportedFormat
    case transcodeFailed

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "This file could not be read."
        case .unsupportedFormat:
            return "No playable video track. Convert the file to H.264 MP4 first."
        case .transcodeFailed:
            return "The file could not be optimised for playback."
        }
    }
}

/// Turns whatever the user gives us (a movie, a GIF, a YouTube link) into one
/// library item whose file plays through the hardware video pipeline.
@MainActor
final class ImportService: ObservableObject {
    struct Progress: Identifiable, Equatable {
        var id: UUID = UUID()
        var title: String
        var detail: String
        var fraction: Double
    }

    @Published private(set) var active: [Progress] = []

    private let store: LibraryStore
    private let youTube = YouTubeImporter()

    init(store: LibraryStore) {
        self.store = store
    }

    var isBusy: Bool {
        !active.isEmpty
    }

    // MARK: - Entry points

    func importFile(_ url: URL) async throws -> WallpaperItem {
        let progressID = UUID()
        let title = WallpaperItem.cleanedTitle(from: url.lastPathComponent)
        add(Progress(id: progressID, title: title, detail: "Reading file", fraction: 0.04))
        defer { remove(progressID) }

        if GIFTranscoder.isGIF(url) {
            return try await importGIF(url, progressID: progressID, title: title)
        }
        return try await importVideo(url, progressID: progressID, title: title)
    }

    func importLink(_ raw: String) async throws -> WallpaperItem {
        guard let link = YouTubeImporter.normalizedLink(raw) else {
            throw YouTubeImportError.invalidLink
        }
        guard YouTubeImporter.isAvailable else {
            throw YouTubeImportError.toolMissing
        }

        let downloadID = UUID()
        add(Progress(id: downloadID, title: "YouTube link", detail: "Contacting YouTube", fraction: 0.02))

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GlintDownload-" + UUID().uuidString, isDirectory: true)
        defer {
            remove(downloadID)
            try? FileManager.default.removeItem(at: directory)
        }

        let file = try await youTube.download(link: link,
                                              into: directory,
                                              maxHeight: store.settings.importResolution.maxHeight.map { Int($0) }) { fraction in
            Task { @MainActor in
                self.update(downloadID, detail: "Downloading", fraction: 0.02 + fraction * 0.5)
            }
        }

        var item = try await importFile(file)
        item.kind = .youtube
        item.origin = link
        return item
    }

    func cancel() {
        youTube.cancel()
    }

    // MARK: - GIF

    private func importGIF(_ url: URL, progressID: UUID, title: String) async throws -> WallpaperItem {
        let itemID = UUID()
        let destination = store.libraryURL.appendingPathComponent(itemID.uuidString + ".mp4")
        let maxHeight = store.settings.importResolution.maxHeight ?? 1080
        let fps = min(store.settings.importFrameRate.value ?? 30, 30)

        update(progressID, detail: "Converting GIF to a loop", fraction: 0.15)

        let output = try await Task.detached(priority: .userInitiated) { () -> GIFTranscoder.Output in
            try GIFTranscoder.convert(source: url,
                                       destination: destination,
                                       maxHeight: maxHeight,
                                       frameRate: fps) { fraction in
                Task { @MainActor in
                    self.update(progressID, detail: "Converting GIF to a loop",
                                 fraction: 0.15 + fraction * 0.62)
                }
            }
        }.value

        update(progressID, detail: "Making a preview", fraction: 0.82)
        let thumbnail = await ThumbnailMaker.write(for: destination,
                                                   into: store.thumbnailsURL,
                                                   name: itemID.uuidString + ".jpg")

        return WallpaperItem(id: itemID,
                              title: title,
                              kind: .gif,
                              fileName: destination.lastPathComponent,
                              thumbnailName: thumbnail?.fileName,
                              pixelWidth: output.width,
                              pixelHeight: output.height,
                              duration: output.duration,
                              frameRate: output.frameRate,
                              byteSize: Self.fileSize(destination),
                              origin: url.lastPathComponent,
                              tintHex: thumbnail?.tintHex ?? "5C6BFF")
    }

    // MARK: - Video

    private func importVideo(_ url: URL, progressID: UUID, title: String) async throws -> WallpaperItem {
        update(progressID, detail: "Inspecting video", fraction: 0.1)
        let info = await MediaInspector.inspect(url: url)
        guard info.hasVideo else { throw ImportFailure.unsupportedFormat }

        let itemID = UUID()
        var importSettings = PlaybackSettings()
        importSettings.resolution = store.settings.importResolution
        importSettings.frameRate = store.settings.importFrameRate

        let needsWork = importSettings.needsComposition(sourceSize: info.displaySize,
                                                        sourceFrameRate: info.frameRate)
        var finalInfo = info
        var destination: URL

        if needsWork {
            update(progressID, detail: "Optimising once for smooth playback", fraction: 0.28)
            let candidate = store.libraryURL.appendingPathComponent(itemID.uuidString + ".mp4")
            do {
                _ = try await VideoTranscoder.export(source: url,
                                                    destination: candidate,
                                                    settings: importSettings,
                                                    info: info)
                destination = candidate
                let measured = await MediaInspector.inspect(url: candidate)
                if measured.hasVideo {
                    finalInfo = measured
                }
            } catch {
                // AVFoundation cannot always re-encode what it can decode (AV1 and
                // HDR sources are the usual cases). The untouched file still plays,
                // so keep it rather than losing the whole import.
                try? FileManager.default.removeItem(at: candidate)
                destination = try copyIntoLibrary(url: url, itemID: itemID)
            }
        } else {
            update(progressID, detail: "Copying into the library", fraction: 0.3)
            destination = try copyIntoLibrary(url: url, itemID: itemID)
        }

        update(progressID, detail: "Making a preview", fraction: 0.86)
        let thumbnail = await ThumbnailMaker.write(for: destination,
                                                   into: store.thumbnailsURL,
                                                   name: itemID.uuidString + ".jpg")

        return WallpaperItem(id: itemID,
                              title: title,
                              kind: .video,
                              fileName: destination.lastPathComponent,
                              thumbnailName: thumbnail?.fileName,
                              pixelWidth: Int(finalInfo.displaySize.width.rounded()),
                              pixelHeight: Int(finalInfo.displaySize.height.rounded()),
                              duration: finalInfo.duration,
                              frameRate: finalInfo.frameRate,
                              byteSize: Self.fileSize(destination),
                              origin: url.lastPathComponent,
                              tintHex: thumbnail?.tintHex ?? "5C6BFF")
    }

    // MARK: - Helpers

    nonisolated static func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    /// Keeps the file exactly as it arrived, when re-encoding it is not an option.
    private func copyIntoLibrary(url: URL, itemID: UUID) throws -> URL {
        let fileExtension = url.pathExtension.isEmpty ? "mp4" : url.pathExtension.lowercased()
        let destination = store.libraryURL.appendingPathComponent(itemID.uuidString + "." + fileExtension)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.copyItem(at: url, to: destination)
        return destination
    }

    func isSupported(_ url: URL) -> Bool {
        let fileExtension = url.pathExtension.lowercased()
        return ["mp4", "mov", "m4v", "gif", "webm", "mkv"].contains(fileExtension)
    }

    private func add(_ progress: Progress) {
        active.append(progress)
    }

    private func update(_ id: UUID, detail: String? = nil, fraction: Double? = nil) {
        guard let index = active.firstIndex(where: { $0.id == id }) else { return }
        if let detail {
            active[index].detail = detail
        }
        if let fraction {
            active[index].fraction = min(1, max(0, fraction))
        }
    }

    private func remove(_ id: UUID) {
        active.removeAll { $0.id == id }
    }
}
