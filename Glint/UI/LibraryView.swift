import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Binding var page: Page

    @EnvironmentObject private var model: AppModel

    @State private var query = ""
    @State private var sort: SortMode = .recent
    @State private var showsAdd = false
    @State private var dropTargeted = false
    @State private var renaming: WallpaperItem?
    @State private var pendingDelete: WallpaperItem?
    @State private var targetDisplayID: String?
    @State private var hoveredSort: SortMode?

    enum SortMode: String, CaseIterable, Identifiable {
        case recent
        case name
        case longest

        var id: String { rawValue }

        var title: String {
            switch self {
            case .recent: return "Newest"
            case .name: return "Name"
            case .longest: return "Longest"
            }
        }
    }

    private var targetDisplay: DisplayInfo? {
        if let targetDisplayID, let display = model.displays.display(withID: targetDisplayID) {
            return display
        }
        return model.displays.mainDisplay
    }

    private var filtered: [WallpaperItem] {
        var result = model.store.items
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            result = result.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
        }
        switch sort {
        case .recent:
            result.sort { $0.createdAt > $1.createdAt }
        case .name:
            result.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .longest:
            result.sort { $0.duration > $1.duration }
        }
        return result
    }

    var body: some View {
        PageScaffold(title: "Library",
                     subtitle: "\(model.store.itemCountLabel) · \(model.store.librarySizeLabel)") {
            toolbar
            content
        } accessory: {
            Button {
                showsAdd = true
            } label: {
                Label("Add wallpaper", systemImage: "plus")
            }
            .glassButton(prominent: true)
        }
        .sheet(isPresented: $showsAdd) {
            AddSourceSheet()
        }
        .sheet(item: $renaming) { item in
            RenameSheet(title: item.title) { newTitle in
                model.rename(item, to: newTitle)
            }
        }
        .alert("Delete this wallpaper?",
               isPresented: Binding(get: { pendingDelete != nil },
                                     set: { if !$0 { pendingDelete = nil } }),
               presenting: pendingDelete) { item in
            Button("Delete", role: .destructive) {
                model.remove(item)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDelete = nil
            }
        } message: { item in
            Text("“\(item.title)” will be removed from Glint. The original file you imported is not touched.")
        }
        .onDrop(of: [UTType.fileURL.identifier, UTType.url.identifier],
                isTargeted: $dropTargeted) { providers in
            handleDrop(providers)
        }
        .overlay {
            if dropTargeted {
                dropOverlay
            }
        }
    }

    private var dropOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.black.opacity(0.55))
            VStack(spacing: 8) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 26, weight: .light))
                Text("Drop to add to your library")
                    .font(.system(size: 13, weight: .semibold))
                Text("MP4, MOV, M4V, GIF or a YouTube link")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textDim)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [7, 6]))
        )
        .padding(6)
        .transition(.opacity)
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textFaint)
                TextField("Search wallpapers", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .frame(minWidth: 108, maxWidth: 186)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.textFaint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassChip(10)

            sortControl

            Spacer(minLength: 8)

            if !model.displays.displays.isEmpty {
                Menu {
                    ForEach(model.displays.displays) { display in
                        Button {
                            targetDisplayID = display.id
                        } label: {
                            if targetDisplay?.id == display.id {
                                Label(display.shortName, systemImage: "checkmark")
                            } else {
                                Text(display.shortName)
                            }
                        }
                    }
                } label: {
                    Label(targetDisplay?.shortName ?? "This Mac", systemImage: "display")
                        .font(.system(size: 11.5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Which display the play buttons target")
            }
        }
    }

    /// The three sort options, drawn here instead of with a segmented `Picker`.
    /// A segmented control splits one fixed width between its labels, which left
    /// *Newest*, *Name* and *Longest* almost touching each other and the edges.
    /// Here every option has a width of its own and its own padding, so the row
    /// has room to breathe and matches the glass of the search field beside it.
    private var sortControl: some View {
        HStack(spacing: 3) {
            ForEach(SortMode.allCases) { mode in
                sortSegment(mode)
            }
        }
        .padding(4)
        .glassChip(12)
        .fixedSize()
    }

    private func sortSegment(_ mode: SortMode) -> some View {
        let selected = sort == mode

        return Button {
            withAnimation(Theme.quick) { sort = mode }
        } label: {
            Text(mode.title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.white : Theme.textDim)
                .lineLimit(1)
                .padding(.horizontal, 13)
                .padding(.vertical, 5)
                .frame(minWidth: 78)
                .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Color.white.opacity(0.17)
                      : (hoveredSort == mode ? Color.white.opacity(0.07) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(selected ? Color.white.opacity(0.22) : Color.clear, lineWidth: 1)
        )
        .onHover { inside in
            withAnimation(Theme.hover) { hoveredSort = inside ? mode : nil }
        }
        .help("Sort by \(mode.title.lowercased())")
        .accessibilityLabel("Sort by \(mode.title.lowercased())")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if model.store.items.isEmpty {
            emptyState
        } else if filtered.isEmpty {
            noResults
        } else {
            grid
        }

        if model.importer.isBusy {
            importing
        }
    }

    private var grid: some View {
        // Every card is exactly one column wide, so a long title or a wide
        // thumbnail can never spill over its neighbour.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 212), spacing: 14)],
                  spacing: 14) {
            ForEach(filtered) { item in
                ItemCard(item: item,
                         isActive: isActive(item)) {
                    if let display = targetDisplay {
                        model.apply(item, to: display.id)
                    }
                } onApplyAll: {
                    model.apply(item, to: nil)
                } onRename: {
                    renaming = item
                } onDelete: {
                    pendingDelete = item
                } onReveal: {
                    NSWorkspace.shared.activateFileViewerSelecting([model.store.fileURL(for: item)])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isActive(_ item: WallpaperItem) -> Bool {
        guard let display = targetDisplay else { return false }
        return model.isShowing(item, on: display.id)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.16))
                    .frame(width: 56, height: 56)
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(Theme.accent)
            }

            Text("Your library is empty")
                .font(.system(size: 15, weight: .semibold))
            Text("Drop a GIF or a video here, or paste a YouTube link. GIFs are converted once so they loop for almost nothing.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textDim)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)

            HStack(spacing: 8) {
                Button {
                    showsAdd = true
                } label: {
                    Label("Add a wallpaper", systemImage: "plus")
                }
                .glassButton(prominent: true)

                Button {
                    page = .settings
                } label: {
                    Label("Import settings", systemImage: "slider.horizontal.3")
                }
                .glassButton()
            }
            .padding(.top, 4)
        }
        .padding(30)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.white.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Theme.panelStroke, style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
        )
    }

    private var noResults: some View {
        VStack(spacing: 6) {
            Text("No wallpapers match “\(query)”")
                .font(.system(size: 13, weight: .medium))
            Text("Try a different word, or clear the search.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textDim)
        }
        .padding(26)
        .frame(maxWidth: .infinity)
        .quietCard(18)
    }

    private var importing: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                ProgressView()
                    .controlSize(.small)
                Text("Working…")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button("Cancel") {
                    model.importer.cancel()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textDim)
            }

            ForEach(model.importer.active) { job in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(job.title)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                        Text(job.detail)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.textDim)
                    }
                    ProgressView(value: job.fraction)
                        .tint(Theme.accent)
                }
            }
        }
        .padding(13)
        .quietCard(16)
    }

    // MARK: - Drops

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false

        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    guard let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in
                        model.importFiles([url])
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                handled = true
                provider.loadObject(ofClass: NSURL.self) { object, _ in
                    guard let loaded = object as? NSURL else { return }
                    let url = loaded as URL
                    Task { @MainActor in
                        model.importLink(url.absoluteString)
                    }
                }
            }
        }

        return handled
    }
}

/// Rename a wallpaper without touching the file on disk.
struct RenameSheet: View {
    let title: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename wallpaper")
                .font(.system(size: 15, weight: .semibold))

            TextField("Name", text: $text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12.5))
                .onSubmit(save)

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear {
            text = title
        }
    }

    private func save() {
        onSave(text)
        dismiss()
    }
}
