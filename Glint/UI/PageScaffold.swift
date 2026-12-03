import SwiftUI

/// The shared page frame: a big title, a subtitle, an accessory in the corner,
/// and a scrolling body. Every page uses it so the app moves as one piece.
struct PageScaffold<Content: View, Accessory: View>: View {
    let title: String
    let subtitle: String
    private let content: () -> Content
    private let accessory: () -> Accessory

    @EnvironmentObject private var model: AppModel
    @State private var availableWidth: CGFloat = 0

    init(title: String,
         subtitle: String,
         @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder accessory: @escaping () -> Accessory) {
        self.title = title
        self.subtitle = subtitle
        self.content = content
        self.accessory = accessory
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if !model.store.enabled || model.pauseReason != nil {
                    pausedBanner
                }
                content()
            }
            .padding(20)
            .frame(maxWidth: 1240, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollIndicators(.hidden)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            availableWidth = width
        }
    }

    /// Says plainly why the desktop is not moving, and offers the way back.
    private var pausedBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "pause.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(Theme.warm)

            VStack(alignment: .leading, spacing: 1) {
                Text(model.pauseReason.map { "Wallpapers paused — \($0)" } ?? "Wallpapers are paused")
                    .font(.system(size: 12, weight: .semibold))
                Text("Your desktop is showing its normal wallpaper until you resume.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textDim)
            }

            Spacer(minLength: 8)

            Button {
                model.setEnabled(true)
            } label: {
                Label("Resume", systemImage: "play.fill")
            }
            .glassButton(prominent: true)
            .fixedSize()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.warm.opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.warm.opacity(0.30), lineWidth: 1)
        )
    }

    /// Side by side when there is room, stacked when the window is narrow, so the
    /// title and the page's buttons never squash each other. The width is measured
    /// rather than guessed with `ViewThatFits`, because that would make the page
    /// demand a much wider minimum than the window needs.
    private var header: some View {
        // Stacked until the width is measured, which keeps the page's minimum
        // width small enough for a narrow window.
        let stacked = availableWidth < 700
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))

        return layout {
            titleBlock
            if !stacked {
                Spacer(minLength: 8)
            }
            accessory()
        }
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension PageScaffold where Accessory == EmptyView {
    init(title: String, subtitle: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, subtitle: subtitle, content: content, accessory: { EmptyView() })
    }
}

/// A small labelled block used all over the settings and displays pages.
struct SectionCard<Content: View>: View {
    let title: String
    let caption: String?
    private let content: () -> Content

    init(_ title: String, caption: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.caption = caption
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                if let caption {
                    Text(caption)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textDim)
                }
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .quietCard(18)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let detail: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(title.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .kerning(0.7)
                    .foregroundStyle(Theme.textFaint)
            }
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textDim)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .quietCard(16)
    }
}

struct Badge: View {
    let text: String
    var color: Color = Theme.accent

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .kerning(0.4)
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(color.opacity(0.16))
            )
            .overlay(
                Capsule().strokeBorder(color.opacity(0.28), lineWidth: 1)
            )
    }
}
