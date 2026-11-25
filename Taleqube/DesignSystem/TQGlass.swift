import SwiftUI

extension EnvironmentValues { @Entry var tqOpaqueGlassPreview = false }

enum TQGlassRole { case control, media, prominent }

private struct TQGlass<S: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.tqOpaqueGlassPreview) private var opaquePreview
    let role: TQGlassRole
    let interactive: Bool
    let shape: S
    let tint: Color?

    func body(content: Content) -> some View {
        if reduceTransparency || opaquePreview {
            let fill: Color = switch role {
            case .control: Color(.secondarySystemBackground)
            case .media: Color.black.opacity(0.55)
            case .prominent: Color.accentColor
            }
            content.background(fill, in: shape)
        } else {
            let base: Glass = role == .media ? .clear : .regular
            let glass = base.tint(tint ?? (role == .prominent ? Color.accentColor : nil))
            content.glassEffect(glass.interactive(interactive), in: shape)
        }
    }
}

extension View {
    func tqGlass(_ role: TQGlassRole = .control, interactive: Bool = true,
                 in shape: some Shape = Capsule(), tint: Color? = nil) -> some View {
        modifier(TQGlass(role: role, interactive: interactive, shape: shape, tint: tint))
    }
}
