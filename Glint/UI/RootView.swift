import SwiftUI

struct RootView: View {
    @ObservedObject private var model = AppModel.shared
    @State private var page: Page = .home

    var body: some View {
        ZStack {
            WindowBackdrop()

            HStack(spacing: 14) {
                Sidebar(page: $page)
                    .frame(width: 238)
                pageContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(14)

            ToastStack(toast: model.toast) {
                withAnimation(Theme.quick) { model.toast = nil }
            }
            .padding(.bottom, 26)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .environmentObject(model)
        .environmentObject(model.store)
        .environmentObject(model.displays)
        .environmentObject(model.power)
        .environmentObject(model.importer)
        .environmentObject(model.sponsors)
        .environmentObject(model.tools)
        .environmentObject(model.updates)
        .frame(minWidth: 900, minHeight: 600)
        .preferredColorScheme(.dark)
        .onAppear { model.start() }
        .sheet(isPresented: Binding(get: { model.showsYtDlpPrompt },
                                     set: { if !$0 { model.dismissYtDlpPrompt(dontAskAgain: false) } })) {
            YtDlpInstallSheet()
                .environmentObject(model)
                .environmentObject(model.tools)
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        Group {
            switch page {
            case .home:
                HomeView(page: $page)
            case .library:
                LibraryView(page: $page)
            case .displays:
                DisplaysView(page: $page)
            case .settings:
                SettingsView()
            }
        }
        .id(page)
        .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .trailing)),
                                removal: .opacity))
        .animation(Theme.pageAnimation, value: page)
    }
}

/// A blurred copy of the active wallpaper under the app, so the glass panels
/// have something real to refract.
struct WindowBackdrop: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.backdropTop, Theme.backdropBottom],
                           startPoint: .top,
                           endPoint: .bottom)

            if let item = model.store.featuredItem,
               let image = model.store.thumbnailImage(for: item) {
                // The picture is sized by its container and clipped to it. A
                // `.fill` image with no size limit reports its own full width,
                // which pushed the whole window out past the sidebar on resize.
                GeometryReader { proxy in
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 70)
                        .clipped()
                }
                .opacity(model.store.settings.animateBackdrop ? 0.32 : 0.20)
                .animation(.easeInOut(duration: 0.7), value: item.id)
            }

            RadialGradient(colors: [Theme.accent.opacity(0.22), .clear],
                           center: .topLeading,
                           startRadius: 30,
                           endRadius: 880)
            RadialGradient(colors: [Theme.accentSoft.opacity(0.18), .clear],
                           center: .bottomTrailing,
                           startRadius: 20,
                           endRadius: 720)
        }
        .ignoresSafeArea()
    }
}

struct ToastStack: View {
    let toast: Toast?
    let onDismiss: () -> Void

    var body: some View {
        VStack {
            if let toast {
                HStack(spacing: 10) {
                    Image(systemName: toast.kind.symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tint(for: toast.kind))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(toast.title)
                            .font(.system(size: 12.5, weight: .semibold))
                        if let message = toast.message {
                            Text(message)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Theme.textDim)
                                .lineLimit(2)
                        }
                    }

                    Spacer(minLength: 10)

                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textDim)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .frame(maxWidth: 480)
                .glassPanel(18)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Theme.quick, value: toast)
    }

    private func tint(for kind: Toast.Kind) -> Color {
        switch kind {
        case .success: return Theme.mint
        case .info: return Theme.accent
        case .error: return Theme.warm
        }
    }
}
