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
            }.horizontalShelfScrolling()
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
                if let platform { TQPlatformMark(platform:platform) }
                Text(isActive || alwaysShowsValue ? value : title)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline.weight(isActive ? .semibold : .regular))
            .padding(.horizontal, 14).frame(minHeight: 36)
            .tqGlass(interactive:false,tint: isActive ? Color(red: 0.74, green: 0.70, blue: 1).opacity(scheme == .dark ? 0.22 : 0.35) : nil)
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
        HStack(spacing:8) {
            Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt,text:$query).focused(focus ?? $localFocus).submitLabel(.search)
                .onSubmit { submit(); if focus == nil { localFocus = false } }
                .accessibilityLabel(prompt)
                .frame(minHeight:44)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName:"xmark.circle.fill").frame(width:44,height:44)
                }.accessibilityLabel("清除搜索")
            }
        }.padding(.leading,16).frame(minHeight:44).tqGlass()
    }
}

/// UIKit's top tabs disappear while its integrated toolbar search is editing.
/// Keep the search field below that shared bar when the sidebar is collapsed.
struct TQPageSearch: ViewModifier {
    @Environment(\.tqLayoutTier) private var tier
    @Binding var query: String
    let prompt: String
    var focus: FocusState<Bool>.Binding
    var submit: () -> Void = {}

    func body(content: Content) -> some View {
        if tier == .regular {
            VStack(alignment:.leading, spacing:8) {
                TQInlineSearchField(query:$query,prompt:prompt,focus:focus,submit:submit).tqPageInset()
                content
            }
        } else {
            content.searchable(text:$query,placement:.toolbar,prompt:Text(prompt))
                .searchFocused(focus).onSubmit(of:.search,submit)
                .searchPresentationToolbarBehavior(.avoidHidingContent)
        }
    }
}
