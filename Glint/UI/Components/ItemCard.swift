import SwiftUI

/// One wallpaper in the library grid.
struct ItemCard: View {
    let item: WallpaperItem
    let isActive: Bool
    var onPick: () -> Void
    var onApplyAll: () -> Void
    var onRename: () -> Void
    var onDelete: () -> Void
    var onReveal: () -> Void

    @EnvironmentObject private var store: LibraryStore
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The picture is measured into the card, never the other way round:
            // an aspect-filled image would otherwise widen the card past its
            // grid cell and overlap the neighbour.
            GeometryReader { proxy in
                ZStack {
                    Color.black
                    thumbnail(size: proxy.size)

                    LinearGradient(colors: [.clear, .black.opacity(0.6)],
                                   startPoint: .center,
                                   endPoint: .bottom)

                    VStack {
                        HStack(spacing: 5) {
                            Badge(text: item.kindLabel.uppercased(),
                                  color: Color(hex: item.tintHex))
                            if isActive {
                                Badge(text: "LIVE", color: Theme.mint)
                            }
                            Spacer(minLength: 4)
                            Text(item.sizeLabel)
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white.opacity(0.85))
                                .lineLimit(1)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.45)))
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 6) {
                            Spacer(minLength: 0)
                            if hovering {
                                actions
                                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                            }
                        }
                    }
                    .padding(8)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
            }
            .frame(height: 132)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(item.detailLine)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .panelBorder(16, active: isActive)
        .shadow(color: .black.opacity(hovering ? 0.35 : 0.2),
                radius: hovering ? 16 : 8,
                x: 0,
                y: hovering ? 7 : 4)
        .scaleEffect(hovering ? 1.012 : 1)
        .animation(Theme.hover, value: hovering)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Use on this display", action: onPick)
            Button("Use on every display", action: onApplyAll)
            Divider()
            Button("Rename…", action: onRename)
            Button("Show in Finder", action: onReveal)
            Divider()
            Button("Delete", action: onDelete)
        }
    }

    @ViewBuilder
    private func thumbnail(size: CGSize) -> some View {
        if let image = store.thumbnailImage(for: item) {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        } else {
            LinearGradient(colors: [Color(hex: item.tintHex).opacity(0.65), .black],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)
            .overlay(
                Image(systemName: item.kindSymbol)
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(0.6))
            )
            .frame(width: size.width, height: size.height)
        }
    }

    private var actions: some View {
        HStack(spacing: 5) {
            Button(action: onPick) {
                Image(systemName: "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Theme.accent.opacity(0.9)))
            }
            .buttonStyle(.plain)
            .help("Use on this display")

            Button(action: onApplyAll) {
                Image(systemName: "display.2")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.18)))
            }
            .buttonStyle(.plain)
            .help("Use on every display")

            Menu {
                Button("Rename…", action: onRename)
                Button("Show in Finder", action: onReveal)
                Divider()
                Button("Delete", action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.18)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 24, height: 24)
        }
    }
}
