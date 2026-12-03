import Foundation

/// One wallpaper in the user's library. Everything is stored as a playable movie
/// file in Application Support; a GIF keeps its `kind` so the UI can label it.
struct WallpaperItem: Identifiable, Codable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case video
        case gif
        case youtube
    }

    var id: UUID = UUID()
    var title: String
    var kind: Kind
    /// File name inside the library folder (always a movie the player can loop).
    var fileName: String
    /// File name inside the thumbnails folder.
    var thumbnailName: String?
    var pixelWidth: Int = 0
    var pixelHeight: Int = 0
    var duration: Double = 0
    var frameRate: Double = 0
    var byteSize: Int64 = 0
    var origin: String = ""
    var createdAt: Date = Date()
    /// Average colour of the thumbnail, used for glass tints and placeholders.
    var tintHex: String = "5C6BFF"

    var aspect: Double {
        guard pixelWidth > 0, pixelHeight > 0 else { return 16.0 / 9.0 }
        return Double(pixelWidth) / Double(pixelHeight)
    }

    var resolutionLabel: String {
        guard pixelWidth > 0, pixelHeight > 0 else { return "Unknown size" }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    var durationLabel: String {
        guard duration.isFinite, duration > 0 else { return "Loops" }
        if duration >= 60 {
            let minutes = Int(duration) / 60
            let seconds = Int(duration) % 60
            return String(format: "%d:%02d", minutes, seconds)
        }
        return String(format: "%.1fs", duration)
    }

    var frameRateLabel: String {
        guard frameRate > 0.5 else { return "" }
        return String(format: "%.0f fps", frameRate)
    }

    var sizeLabel: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: byteSize)
    }

    var kindLabel: String {
        switch kind {
        case .video: return "Video"
        case .gif: return "GIF"
        case .youtube: return "YouTube"
        }
    }

    var kindSymbol: String {
        switch kind {
        case .video: return "film"
        case .gif: return "photo.stack"
        case .youtube: return "play.rectangle"
        }
    }

    var detailLine: String {
        var parts = [resolutionLabel]
        if !frameRateLabel.isEmpty { parts.append(frameRateLabel) }
        parts.append(durationLabel)
        return parts.joined(separator: " · ")
    }

    /// A short, human title from a file name or a YouTube title.
    static func cleanedTitle(from raw: String) -> String {
        var name = raw
        if let dot = name.lastIndex(of: "."), name.distance(from: name.startIndex, to: dot) > 0 {
            name = String(name[name.startIndex..<dot])
        }
        name = name.replacingOccurrences(of: "_", with: " ")
        name = name.replacingOccurrences(of: "-", with: " ")
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count > 48 {
            name = String(name.prefix(48)).trimmingCharacters(in: .whitespaces) + "…"
        }
        return name.isEmpty ? "Untitled wallpaper" : name
    }
}
