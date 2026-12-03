import SwiftUI

struct Sidebar: View {
    @Binding var page: Page
    @EnvironmentObject private var model: AppModel
    @Namespace private var pill

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.bottom, 8)

            // Only the middle scrolls: the master switch at the bottom is the
            // one control that must never be pushed off the sidebar.
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    navigation
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)

            statusPanel
        }
        // The traffic lights float over the top-left of a title-less window, so
        // the brand starts below them.
        .padding(.horizontal, 14)
        .padding(.top, 30)
        .padding(.bottom, 14)
        .glassPanel(26)
    }

    private var brand: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.logoTop, Theme.logoBottom],
                                         startPoint: .topLeading,
                                         endPoint: .bottomTrailing))
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 0) {
                Text("Glint")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text("live desktop")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textDim)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 16)
    }

    private var navigation: some View {
        VStack(spacing: 4) {
            ForEach(Page.allCases) { item in
                SidebarRow(page: item, selected: page == item, pill: pill) {
                    withAnimation(Theme.pageAnimation) {
                        page = item
                    }
                }
            }
        }
    }

    private var statusPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                    .shadow(color: statusColor.opacity(0.8), radius: 5)
                Text(model.statusText)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }

            Toggle(isOn: Binding(get: { model.store.enabled },
                                 set: { model.setEnabled($0) })) {
                Text("Desktop playing")
                    .font(.system(size: 11.5))
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .tint(Theme.accent)
        }
        .padding(11)
        .quietCard(14)
        .padding(.top, 10)
    }

    private var statusColor: Color {
        switch model.statusTone {
        case .live: return Theme.mint
        case .paused: return Theme.warm
        case .empty: return Theme.textFaint
        }
    }
}

private struct SidebarRow: View {
    let page: Page
    let selected: Bool
    let pill: Namespace.ID
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(page.title)
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Color.white : Color.white.opacity(hovering ? 0.9 : 0.6))
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.13))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "sidebar-pill", in: pill)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.hover, value: hovering)
    }
}
