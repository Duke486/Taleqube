import SwiftUI

struct PressableCardStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.18),
                    radius: configuration.isPressed ? 5 : 10, y: 6)
            .animation(reduceMotion ? nil : .snappy, value: configuration.isPressed)
    }
}

struct TQIconButton: View {
    let systemImage: String
    let label: String
    var role: TQGlassRole = .control
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.body.weight(.medium)).frame(width: 44, height: 44)
                .tqGlass(role, in: Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

extension View {
    /// Pair the artwork-derived fill with the ink that contrasts against it.
    func artworkPrimaryButton(_ theme: ArtworkTheme) -> some View {
        self.buttonStyle(.glassProminent)
            .tint(theme.accent.color)
            .foregroundStyle(theme.accent.luminance > 0.179 ? Color.black : Color.white)
    }
}
