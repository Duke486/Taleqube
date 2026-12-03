import SwiftUI

struct TQFilterBar<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewBuilder let content: () -> Content

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8, content: content)
        } else {
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8, content: content)
                }
                .background(FilterScrollAxisLock().allowsHitTesting(false))
            }
            .frame(height: 44)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .scrollIndicators(.hidden)
        }
    }
}

private struct FilterScrollAxisLock: UIViewRepresentable {
    func makeUIView(context: Context) -> AxisLockView { AxisLockView() }
    func updateUIView(_ view: AxisLockView, context: Context) { view.lockVerticalAxis() }

    final class AxisLockView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            lockVerticalAxis()
        }

        func lockVerticalAxis() {
            var ancestor = superview
            while let view = ancestor {
                if let scrollView = view as? UIScrollView {
                    scrollView.alwaysBounceVertical = false
                    scrollView.bouncesVertically = false
                    scrollView.transfersVerticalScrollingToParent = false
                    scrollView.isDirectionalLockEnabled = true
                    return
                }
                ancestor = view.superview
            }
        }
    }
}

struct TQFilterChip<MenuContent: View>: View {
    let title: String
    let value: String
    let isActive: Bool
    var platform: Catalog?
    var alwaysShowsValue = false
    @ViewBuilder let menu: () -> MenuContent
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Menu { menu().pickerStyle(.inline) } label: {
            HStack(spacing: 4) {
                if let platform { TQPlatformMark(platform: platform) }
                Text(isActive || alwaysShowsValue ? value : title)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(isActive ? .semibold : .regular))
            .foregroundStyle(isActive ? Color.accentColor : .primary)
            .padding(.horizontal, 14).frame(minHeight: 36)
            .tqGlass(interactive: true, tint: isActive ? Color.accentColor.opacity(scheme == .dark ? 0.24 : 0.14) : nil)
            .frame(minHeight: 44).contentShape(.rect)
        }
        .accessibilityLabel(title + "，" + value).accessibilityHint("轻点两下更改")
    }
}

struct TQInlineSearchField: View {
    @Binding var query: String
    let prompt: String
    var focus: FocusState<Bool>.Binding?
    var submit: () -> Void = {}
    @FocusState private var localFocus: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $query).focused(focus ?? $localFocus).submitLabel(.search)
                .onSubmit { submit(); if focus == nil { localFocus = false } }
                .accessibilityLabel(prompt)
                .frame(minHeight: 44)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("清除搜索")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, query.isEmpty ? 12 : 4)
        .frame(minHeight: 44)
        .tqGlass(interactive: true)
    }
}

/// UIKit's top tabs disappear while its integrated toolbar search is editing.
/// In `.regular` (collapsed sidebar with top tabs), pages render `TQInlineSearchField`
/// directly in their scroll header instead of attaching a sticky bar under large titles.
struct TQPageSearch: ViewModifier {
    @Environment(\.tqLayoutTier) private var tier
    @Binding var query: String
    let prompt: String
    var focus: FocusState<Bool>.Binding
    var submit: () -> Void = {}

    func body(content: Content) -> some View {
        if tier == .regular {
            content
        } else {
            content.searchable(text: $query, placement: .toolbar, prompt: Text(prompt))
                .searchFocused(focus).onSubmit(of: .search, submit)
                .searchPresentationToolbarBehavior(.avoidHidingContent)
        }
    }
}
