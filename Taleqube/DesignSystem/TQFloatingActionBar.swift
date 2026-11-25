import SwiftUI

struct TQFloatingActionBar<Content: View>: View {
    @Environment(\.tqLayoutTier) private var tier
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder let content: () -> Content
    var body: some View {
        GlassEffectContainer(spacing: 8) {
            Group {
                if typeSize.isAccessibilitySize { HStack(spacing: 4, content: content).labelStyle(.iconOnly) }
                else { HStack(spacing: 4, content: content) }
            }
            .padding(8).frame(maxWidth:tier == .compact ? .infinity : 560,minHeight:56).tqGlass()
            .glassEffectTransition(reduceMotion ? .identity : .materialize)
        }
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain).accessibilityLabel("批量操作")
    }
}
