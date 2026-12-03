import SwiftUI

/// One advertising or sponsorship placement. Glint fills each slot with a house
/// card and reads real campaigns from `sponsors.json`.
///
/// **Nothing uses this at the moment.** The placements are switched off, and no
/// page draws them; the view, `sponsors.json`, `SponsorService` and the `Slot`
/// list are all kept so they can be turned back on by putting a
/// `SponsorSlotView(slot:)` back in the page it belongs to. `showSponsors` in the
/// settings still gates it, and Settings still manages the file.
struct SponsorSlotView: View {
    let slot: Sponsor.Slot
    var compact: Bool = false
    var wide: Bool = false

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var sponsors: SponsorService
    @State private var index = 0
    @State private var hovering = false

    private var available: [Sponsor] {
        sponsors.sponsors(for: slot)
    }

    private var current: Sponsor? {
        guard !available.isEmpty else { return nil }
        let position = min(max(0, index), available.count - 1)
        return available[position]
    }

    var body: some View {
        if model.store.settings.showSponsors {
            VStack(spacing: 6) {
                if let current {
                    card(for: current)
                        .transition(.opacity)
                }
                if available.count > 1 {
                    HStack(spacing: 4) {
                        ForEach(available.indices, id: \.self) { position in
                            Circle()
                                .fill(position == index
                                      ? Color.white.opacity(0.85)
                                      : Color.white.opacity(0.22))
                                .frame(width: 4, height: 4)
                        }
                    }
                }
            }
            .animation(Theme.quick, value: index)
            .task(id: available.count) {
                guard available.count > 1 else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 9_000_000_000)
                    if Task.isCancelled { return }
                    withAnimation(Theme.quick) {
                        index = (index + 1) % max(1, available.count)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func card(for sponsor: Sponsor) -> some View {
        Button {
            sponsors.openSponsor(sponsor)
        } label: {
            if compact {
                compactCard(sponsor)
            } else if wide {
                wideCard(sponsor)
            } else {
                standardCard(sponsor)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(sponsor.isPlaceholder ? "Sponsorship placement · \(slot.hint)" : sponsor.headline)
    }

    private func compactCard(_ sponsor: Sponsor) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "megaphone.fill")
                    .font(.system(size: 7.5, weight: .bold))
                Text(sponsor.isPlaceholder ? "YOUR AD HERE" : "SPONSORED")
                    .font(.system(size: 8.5, weight: .semibold))
                    .kerning(0.6)
            }
            .foregroundStyle(Theme.textFaint)

            Text(sponsor.headline)
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)

            if !sponsor.isPlaceholder {
                Text(sponsor.body)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: sponsor.tintHex).opacity(hovering ? 0.30 : 0.18))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(hex: sponsor.tintHex).opacity(0.34),
                              style: StrokeStyle(lineWidth: 1, dash: sponsor.isPlaceholder ? [4, 4] : []))
        )
    }

    private func standardCard(_ sponsor: Sponsor) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: sponsor.tintHex).opacity(0.35))
                Image(systemName: sponsor.isPlaceholder ? "plus" : "megaphone.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 3) {
                Text(sponsor.isPlaceholder ? "YOUR AD HERE" : "SPONSORED")
                    .font(.system(size: 8.5, weight: .semibold))
                    .kerning(0.7)
                    .foregroundStyle(Theme.textFaint)
                Text(sponsor.headline)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(sponsor.body)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .layoutPriority(1)

            Spacer(minLength: 8)

            Text(sponsor.cta)
                .font(.system(size: 10.5, weight: .semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .glassChip(9)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: sponsor.tintHex).opacity(hovering ? 0.18 : 0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color(hex: sponsor.tintHex).opacity(0.28),
                              style: StrokeStyle(lineWidth: 1, dash: sponsor.isPlaceholder ? [5, 5] : []))
        )
    }

    private func wideCard(_ sponsor: Sponsor) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(sponsor.isPlaceholder ? "SPONSORSHIP PLACEMENT" : "SPONSORED")
                        .font(.system(size: 8.5, weight: .semibold))
                        .kerning(0.8)
                        .foregroundStyle(Theme.textFaint)
                    Text(slot.title)
                        .font(.system(size: 8.5))
                        .foregroundStyle(Theme.textFaint)
                }
                Text(sponsor.headline)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Text(sponsor.body)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textDim)
                    .lineLimit(1)
                    .multilineTextAlignment(.leading)
            }
            .layoutPriority(1)

            Spacer(minLength: 10)

            HStack(spacing: 5) {
                Text(sponsor.cta)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassTint(Color(hex: sponsor.tintHex), cornerRadius: 10)
            // The chip keeps its size; the headline next to it truncates instead,
            // so a narrow card never squeezes the call to action into a sliver.
            .fixedSize()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: sponsor.tintHex).opacity(hovering ? 0.16 : 0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color(hex: sponsor.tintHex).opacity(0.26),
                              style: StrokeStyle(lineWidth: 1, dash: sponsor.isPlaceholder ? [5, 5] : []))
        )
    }
}
