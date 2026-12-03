import SwiftUI

/// One place for the app's look: Liquid Glass panels, spring timings and the
/// backdrop colours that sit behind all that glass.
enum Theme {
    static let radius: CGFloat = 22
    static let smallRadius: CGFloat = 14

    /// Page changes, panel reveals.
    static let pageAnimation = Animation.spring(response: 0.46, dampingFraction: 0.84)
    /// Hover states, toasts, small movements.
    static let quick = Animation.spring(response: 0.28, dampingFraction: 0.82)
    static let hover = Animation.easeOut(duration: 0.18)

    static let accent = Color(red: 0.44, green: 0.55, blue: 1.00)
    /// The logo's matte pair: a soft slate-periwinkle and a muted slate-violet.
    /// Same lightness as the old violet, far less saturated, so it sits quietly
    /// on the dark glass and the white mark still reads.
    static let logoTop = Color(red: 0.56, green: 0.62, blue: 0.80)
    static let logoBottom = Color(red: 0.43, green: 0.46, blue: 0.66)
    static let accentSoft = Color(red: 0.50, green: 0.52, blue: 0.74)
    static let mint = Color(red: 0.40, green: 0.85, blue: 0.72)
    static let warm = Color(red: 1.00, green: 0.60, blue: 0.38)

    static let backdropTop = Color(red: 0.078, green: 0.086, blue: 0.120)
    static let backdropBottom = Color(red: 0.030, green: 0.032, blue: 0.046)
    static let panelStroke = Color.white.opacity(0.085)
    static let textDim = Color.white.opacity(0.60)
    static let textFaint = Color.white.opacity(0.38)
}

extension View {
    /// Liquid Glass on macOS 26, and the closest material on older systems.
    @ViewBuilder
    func glassPanel(_ cornerRadius: CGFloat = Theme.radius) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(.ultraThinMaterial,
                       in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.panelStroke, lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    func glassChip(_ cornerRadius: CGFloat = 14) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(.ultraThinMaterial,
                       in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Theme.panelStroke, lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    func glassTint(_ color: Color, cornerRadius: CGFloat = Theme.smallRadius) -> some View {
        if #available(macOS 26.0, *) {
            glassEffect(.regular.tint(color.opacity(0.42)).interactive(),
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            background(color.opacity(0.22),
                       in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(color.opacity(0.35), lineWidth: 1)
                )
        }
    }

    /// Buttons get the real Liquid Glass styles where they exist.
    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else {
            if prominent {
                buttonStyle(.borderedProminent)
            } else {
                buttonStyle(.bordered)
            }
        }
    }

    func panelBorder(_ cornerRadius: CGFloat = Theme.smallRadius, active: Bool = false) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(active ? Color.white.opacity(0.34) : Theme.panelStroke, lineWidth: 1)
        )
    }

    func quietCard(_ cornerRadius: CGFloat = Theme.smallRadius) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.panelStroke, lineWidth: 1)
        )
    }
}

extension Color {
    init(hex: String) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") {
            value.removeFirst()
        }
        var number: UInt64 = 0
        Scanner(string: value).scanHexInt64(&number)
        let red = Double((number >> 16) & 0xFF) / 255
        let green = Double((number >> 8) & 0xFF) / 255
        let blue = Double(number & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }
}
