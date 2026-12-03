import SwiftUI

struct DisplaysView: View {
    @Binding var page: Page

    @EnvironmentObject private var model: AppModel

    var body: some View {
        PageScaffold(title: "Displays",
                     subtitle: subtitle) {
            if model.displays.displays.isEmpty {
                empty
            } else {
                ForEach(model.displays.displays) { display in
                    DisplayCard(display: display)
                }
            }
        } accessory: {
            HStack(spacing: 8) {
                Text(model.displays.displays.count == 1
                     ? "1 display connected"
                     : "\(model.displays.displays.count) displays connected")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textDim)
                Button {
                    model.displays.refresh()
                    model.syncNow()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .glassButton()
            }
        }
    }

    private var subtitle: String {
        if model.displays.displays.isEmpty {
            return "macOS has not reported any displays yet."
        }
        return "Each display can have its own wallpaper, frame rate, resolution and fit."
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "display")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Theme.textDim)
            Text("No displays found")
                .font(.system(size: 13, weight: .medium))
            Text("Plug a monitor in, or press Refresh.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textFaint)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
        .quietCard(18)
    }
}

private struct DisplayCard: View {
    let display: DisplayInfo

    @EnvironmentObject private var model: AppModel
    @State private var hovering = false

    private var assignment: DisplayAssignment {
        model.store.assignment(for: display.id)
    }

    private var item: WallpaperItem? {
        model.store.item(withID: model.store.effectiveItemID(for: display.id))
    }

    private var settings: PlaybackSettings {
        model.store.effectiveSettings(for: display.id)
    }

    var body: some View {
        VStack(spacing: 13) {
            header
            Divider()
                .overlay(Theme.panelStroke)
            controls
        }
        .padding(15)
        .quietCard(20)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(hovering ? Color.white.opacity(0.14) : Color.clear, lineWidth: 1)
        )
        .onHover { hovering = $0 }
        .animation(Theme.hover, value: hovering)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            ScreenMock(aspect: display.aspect,
                       image: item.flatMap { model.store.thumbnailImage(for: $0) },
                       tint: item.map { Color(hex: $0.tintHex) } ?? Theme.accent,
                       badge: display.roleLabel,
                       isLive: model.store.enabled && model.pauseReason == nil)
                .frame(minWidth: 96, idealWidth: 148, maxWidth: 168)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(display.shortName)
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    if display.isBuiltIn {
                        Badge(text: "BUILT-IN", color: Theme.textDim)
                    }
                    if display.isMain {
                        Badge(text: "MAIN", color: Theme.accent)
                    }
                }

                Text("\(display.pixelLabel) · \(String(format: "%.0f×", display.scale)) scale")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textDim)

                HStack(spacing: 6) {
                    wallpaperMenu
                    if !assignment.followsGlobal {
                        Button {
                            model.followGlobal(for: display.id)
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textDim)
                        .help("Follow the wallpaper used by every display")
                    }
                }
                .padding(.top, 2)

                if let item {
                    Text(item.detailLine)
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                        .lineLimit(1)
                } else {
                    Text("Nothing assigned to this display")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                        .lineLimit(1)
                }
            }
            .layoutPriority(1)

            Spacer(minLength: 0)
        }
    }

    private var wallpaperMenu: some View {
        Menu {
            Button {
                model.followGlobal(for: display.id)
            } label: {
                Label("Follow all displays",
                      systemImage: assignment.followsGlobal ? "checkmark" : "rectangle.on.rectangle")
            }

            Divider()

            if model.store.items.isEmpty {
                Text("Add a wallpaper in the library")
            } else {
                ForEach(model.store.items) { candidate in
                    Button {
                        model.apply(candidate, to: display.id)
                    } label: {
                        Label(candidate.title,
                              systemImage: model.isShowing(candidate, on: display.id)
                                ? "checkmark"
                                : candidate.kindSymbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: item == nil ? "plus.circle" : "photo")
                    .font(.system(size: 10, weight: .semibold))
                Text(item?.title ?? "Choose a wallpaper")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(Theme.textFaint)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .glassChip(9)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var controls: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 12, alignment: .leading)],
                      alignment: .leading,
                      spacing: 10) {
                labelled("Frame rate") {
                    // A menu, not a segmented row: five segments need more room
                    // than a card can give and used to overlap the next control.
                    Picker("", selection: frameRateBinding) {
                        ForEach(FrameRateChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }

                labelled("Resolution") {
                    Picker("", selection: resolutionBinding) {
                        ForEach(ResolutionChoice.allCases) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }

                labelled("Fit") {
                    Picker("", selection: fillBinding) {
                        ForEach(FillMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }

            HStack(alignment: .bottom, spacing: 12) {
                labelled("Dim") {
                    HStack(spacing: 7) {
                        Slider(value: dimBinding, in: 0...0.75)
                            .frame(maxWidth: 160)
                            .tint(Theme.accent)
                        Text(String(format: "%.0f%%", settings.dim * 100))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textDim)
                            .frame(width: 32, alignment: .leading)
                    }
                }
                .frame(maxWidth: 220, alignment: .leading)

                Spacer(minLength: 8)

                if assignment.settings != nil {
                    Button("Use the app default") {
                        model.setPlayback(nil, for: display.id)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.accent)
                    .fixedSize()
                } else {
                    Text("Following the app default")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.textFaint)
                        .lineLimit(1)
                }
            }
        }
    }

    private func labelled<Content: View>(_ title: String,
                                          @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .semibold))
                .kerning(0.6)
                .foregroundStyle(Theme.textFaint)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var frameRateBinding: Binding<FrameRateChoice> {
        Binding(get: { settings.frameRate }, set: { value in
            var updated = settings
            updated.frameRate = value
            model.setPlayback(updated, for: display.id)
        })
    }

    private var resolutionBinding: Binding<ResolutionChoice> {
        Binding(get: { settings.resolution }, set: { value in
            var updated = settings
            updated.resolution = value
            model.setPlayback(updated, for: display.id)
        })
    }

    private var fillBinding: Binding<FillMode> {
        Binding(get: { settings.fill }, set: { value in
            var updated = settings
            updated.fill = value
            model.setPlayback(updated, for: display.id)
        })
    }

    private var dimBinding: Binding<Double> {
        Binding(get: { settings.dim }, set: { value in
            var updated = settings
            updated.dim = value
            model.setPlayback(updated, for: display.id)
        })
    }
}
