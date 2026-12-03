import AppKit
import SwiftUI

/// A tiny representation of a monitor, used on the Displays page.
///
/// The frame keeps the display's aspect ratio and the picture is measured into
/// that frame exactly, then clipped: a video that is wider or taller than the
/// display is cropped, never stretched and never spilling outside the mock.
struct ScreenMock: View {
    var aspect: Double = 16.0 / 9.0
    var image: NSImage?
    var tint: Color = Theme.accent
    var badge: String?
    var isLive: Bool = true

    var body: some View {
        Color.black
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    picture(size: proxy.size)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            )
            .overlay(alignment: .bottomTrailing) {
                if let badge {
                    Text(badge)
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(4)
                }
            }
            .overlay(alignment: .topLeading) {
                if !isLive {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(4)
                        .background(Circle().fill(Color.black.opacity(0.5)))
                        .padding(4)
                }
            }
            .shadow(color: .black.opacity(0.45), radius: 12, x: 0, y: 6)
    }

    @ViewBuilder
    private func picture(size: CGSize) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
        } else {
            ZStack {
                LinearGradient(colors: [tint.opacity(0.5), Color.black.opacity(0.9)],
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing)
                Image(systemName: "display")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
            }
        }
    }
}
