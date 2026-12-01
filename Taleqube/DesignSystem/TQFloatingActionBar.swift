import SwiftUI

struct TQFloatingActionBar<Content: View>: View {
    @Environment(\.tqLayoutTier) private var tier
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder let content: () -> Content
    var body: some View {
        GlassEffectContainer(spacing: 8) {
            Group {
                if typeSize.isAccessibilitySize { HStack(spacing: 8, content: content).labelStyle(.iconOnly) }
                else { HStack(spacing: 8, content: content) }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.plain)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(maxWidth: tier == .compact ? .infinity : 560, minHeight: 52)
            .tqGlass()
            .glassEffectTransition(reduceMotion ? .identity : .materialize)
        }
        .padding(.horizontal, TQ.Spacing.l)
        .accessibilityElement(children: .contain).accessibilityLabel("批量操作")
    }
}
