import SwiftUI

enum LayoutTier {
    case wide, regular, compact
    var inset: CGFloat {
        switch self { case .wide: 32; case .regular: 24; case .compact: 16 }
    }
}

extension EnvironmentValues {
    @Entry var tqLayoutTier: LayoutTier = .compact
}

private struct PageInset: ViewModifier {
    @Environment(\.tqLayoutTier) private var tier
    let edges: Edge.Set
    func body(content: Content) -> some View { content.padding(edges, tier.inset) }
}

extension View {
    func tqPageInset(_ edges: Edge.Set = .horizontal) -> some View {
        modifier(PageInset(edges: edges))
    }
}
