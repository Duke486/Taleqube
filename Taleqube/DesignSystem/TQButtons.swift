import SwiftUI

struct PressableCardStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: configuration.isPressed)
    }
}

private struct ArtworkSecondaryButtonStyle: ButtonStyle {
    let theme: ArtworkTheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(theme.primary.color)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(theme.raised.color, in: Capsule())
            .overlay { Capsule().strokeBorder(theme.secondary.color.opacity(0.22), lineWidth: 0.5) }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: configuration.isPressed)
    }
}

extension View {
    /// Pair the artwork-derived fill with the ink that contrasts against it (for floating chrome bars).
    func artworkPrimaryButton(_ theme: ArtworkTheme) -> some View {
        self.buttonStyle(.glassProminent)
            .tint(theme.accent.color)
            .foregroundStyle(theme.accent.luminance > 0.179 ? Color.black : Color.white)
    }

    /// Solid accent capsule button for scrolling content inside artwork-themed sheets.
    func artworkContentPrimaryButton(_ theme: ArtworkTheme) -> some View {
        self.buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(theme.accent.color)
            .foregroundStyle(theme.accent.luminance > 0.179 ? Color.black : Color.white)
    }

    /// Soft raised surface capsule button for secondary actions inside artwork-themed content.
    func artworkContentSecondaryButton(_ theme: ArtworkTheme) -> some View {
        self.buttonStyle(ArtworkSecondaryButtonStyle(theme: theme))
    }
}
