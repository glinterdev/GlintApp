import SwiftUI

struct HomeView: View {
    @Binding var page: Page

    @EnvironmentObject private var model: AppModel
    @State private var focusedDisplayID: String?
    @State private var showsAdd = false

    private var focusDisplay: DisplayInfo? {
        if let focusedDisplayID, let display = model.displays.display(withID: focusedDisplayID) {
            return display
        }
        return model.displays.mainDisplay
    }

    private var activeItem: WallpaperItem? {
        guard let display = focusDisplay else { return nil }
        return model.resolvedItem(for: display.id)
    }

    private var activeSettings: PlaybackSettings {
        guard let display = focusDisplay else { return model.store.settings.defaultPlayback }
        return model.store.effectiveSettings(for: display.id)
    }

    var body: some View {
        PageScaffold(title: "Now showing",
                     subtitle: subtitle) {
            hero
            stats
            quickPicks
        } accessory: {
            HStack(spacing: 8) {
                statusPill
                Button {
                    model.setEnabled(!model.store.enabled)
                } label: {
                    Label(model.store.enabled ? "Pause" : "Resume",
                          systemImage: model.store.enabled ? "pause.fill" : "play.fill")
                }
                .glassButton()
            }
        }
        .sheet(isPresented: $showsAdd) {
            AddSourceSheet()
        }
    }

    private var subtitle: String {
        if model.store.items.isEmpty {
            return "Add a GIF, a video, or a YouTube link to bring your desktop to life."
        }
        var text = model.statusText
        if let display = focusDisplay {
            text += " · \(display.shortName)"
        }
        return text
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
            Text(model.store.enabled ? "Playing" : "Paused")
                .font(.system(size: 10.5, weight: .semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .glassChip(9)
    }

    private var statusColor: Color {
        switch model.statusTone {
        case .live: return Theme.mint
        case .paused: return Theme.warm
        case .empty: return Theme.textFaint
        }
    }

    // MARK: - Hero

    private var hero: some View {
        ZStack {
            Color.black

            if let item = activeItem, let url = model.store.existingFileURL(for: item) {
                VideoPreview(url: url, muted: true, gravity: activeSettings.fill.videoGravity)
            } else {
                emptyHeroBackground
            }

            LinearGradient(colors: [.clear, .black.opacity(0.85)],
                           startPoint: .center,
                           endPoint: .bottom)

            VStack {
                if model.displays.displays.count > 1 {
                    displayChips
                }
                Spacer(minLength: 0)
                heroFooter
            }
            .padding(16)
        }
        .frame(height: 340)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 26, x: 0, y: 14)
    }

    private var emptyHeroBackground: some View {
        ZStack {
            LinearGradient(colors: [Theme.accent.opacity(0.35), Color.black.opacity(0.9)],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)

            // Only the mark here: the footer already says what to do, so a second
            // explanation on top of it just looked cluttered.
            Image(systemName: "sparkles.tv")
                .font(.system(size: 40, weight: .ultraLight))
                .foregroundStyle(.white.opacity(0.32))
                .padding(.bottom, 30)
        }
    }

    private var displayChips: some View {
        HStack(spacing: 6) {
            ForEach(model.displays.displays) { display in
                Button {
                    withAnimation(Theme.quick) {
                        focusedDisplayID = display.id
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                            .font(.system(size: 9, weight: .semibold))
                        Text(display.shortName)
                            .font(.system(size: 10, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .foregroundStyle(focusDisplay?.id == display.id ? Color.white : Color.white.opacity(0.7))
                    .background(
                        Capsule().fill(Color.black.opacity(focusDisplay?.id == display.id ? 0.55 : 0.3))
                    )
                    .overlay(
                        Capsule().strokeBorder(Color.white.opacity(focusDisplay?.id == display.id ? 0.4 : 0.12),
                                                lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private var heroFooter: some View {
        // Always stacked: title and buttons can never collide, and the hero
        // never grows wider than the page.
        VStack(alignment: .leading, spacing: 12) {
            heroInfo
            heroActions
        }
    }

    private var heroInfo: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let item = activeItem {
                HStack(spacing: 6) {
                    Badge(text: item.kindLabel.uppercased(), color: Color(hex: item.tintHex))
                    Badge(text: activeSettings.summary, color: Theme.accent)
                }
                Text(item.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("\(item.resolutionLabel) · \(item.durationLabel) · \(focusDisplay?.shortName ?? "your display")")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(1)
            } else {
                Text(model.store.items.isEmpty ? "Your desktop is still." : "No wallpaper on this display")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Pick something from your library, or add a new one.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.68))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .layoutPriority(1)
    }

    private var heroActions: some View {
        HStack(spacing: 8) {
            if !model.store.items.isEmpty {
                Button {
                    if let item = activeItem {
                        model.apply(item, to: nil)
                    }
                } label: {
                    Label("Every display", systemImage: "display.2")
                }
                .glassButton()

                Button {
                    page = .library
                } label: {
                    Label("Library", systemImage: "square.grid.2x2")
                }
                .glassButton()
            }

            Button {
                showsAdd = true
            } label: {
                Label("Add", systemImage: "plus")
            }
            .glassButton(prominent: true)
        }
        .fixedSize()
    }

    // MARK: - Stats

    private var stats: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 172), spacing: 10)],
                  alignment: .leading,
                  spacing: 10) {
            StatTile(title: "Displays",
                     value: "\(model.displays.displays.count)",
                     detail: "\(model.activeDisplayCount) showing a wallpaper",
                     symbol: "display")

            StatTile(title: "Library",
                     value: "\(model.store.items.count)",
                     detail: model.store.librarySizeLabel,
                     symbol: "square.stack.3d.up")

            StatTile(title: "Quality",
                     value: activeSettings.resolution == .source ? "Source" : activeSettings.resolution.title,
                     detail: activeSettings.frameRate == .source
                        ? "Matching the source frame rate"
                        : "\(activeSettings.frameRate.badge) fps cap",
                     symbol: "dial.medium")
        }
    }

    // MARK: - Quick switch

    private var quickPicks: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Quick switch")
                    .font(.system(size: 13, weight: .semibold))
                    .layoutPriority(1)
                Text(focusDisplay?.shortName ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if !model.store.items.isEmpty {
                    Text("Tap to use on this display · right-click for every display")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            if model.store.items.isEmpty {
                Button {
                    showsAdd = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Add your first wallpaper")
                                .font(.system(size: 12, weight: .semibold))
                            Text("GIF, MP4, MOV or a YouTube link")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.textDim)
                        }
                        Spacer()
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.panelStroke, style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    )
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 9) {
                        ForEach(model.store.items) { item in
                            QuickPick(item: item,
                                      isActive: activeItem?.id == item.id) {
                                if let display = focusDisplay {
                                    model.apply(item, to: display.id)
                                }
                            } onAll: {
                                model.apply(item, to: nil)
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

private struct QuickPick: View {
    let item: WallpaperItem
    let isActive: Bool
    let onPick: () -> Void
    let onAll: () -> Void

    @EnvironmentObject private var store: LibraryStore
    @State private var hovering = false

    var body: some View {
        Button(action: onPick) {
            VStack(alignment: .leading, spacing: 5) {
                thumbnail
                    .frame(width: 138, height: 78)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isActive ? Theme.mint.opacity(0.85) : Theme.panelStroke,
                                          lineWidth: isActive ? 1.6 : 1)
                    )

                Text(item.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .frame(width: 138, alignment: .leading)
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(hovering ? 0.10 : 0.045))
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.hover, value: hovering)
        .contextMenu {
            Button("Use on this display", action: onPick)
            Button("Use on every display", action: onAll)
        }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let image = store.thumbnailImage(for: item) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            LinearGradient(colors: [Color(hex: item.tintHex).opacity(0.7), .black],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)
            .overlay(
                Image(systemName: item.kindSymbol)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
            )
        }
    }
}
