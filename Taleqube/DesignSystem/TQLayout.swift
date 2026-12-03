import SwiftUI

struct TQSectionHeader<Accessory: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    var detail: String?
    @ViewBuilder let accessory: () -> Accessory
    init(_ title: String, detail: String? = nil, @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title
        self.detail = detail
        self.accessory = accessory
    }
    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                accessory()
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                Spacer(minLength: 8)
                accessory()
            }
        }
    }
}

extension View {
    func tqCard(_ fill: Color = Color(.secondarySystemBackground)) -> some View {
        padding(TQ.Spacing.l).frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rect(cornerRadius: TQ.Radius.card))
            .overlay { RoundedRectangle(cornerRadius: TQ.Radius.card).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5) }
    }

    /// Register custom column filter bars with the native translucent scroll edge so
    /// content flows behind the floating glass controls with soft progressive blur.
    ///
    /// Design constraint: NEVER replace this with a solid opaque background header
    /// (e.g. `Color(.systemBackground)` + `Divider` in a `VStack`) above the `ScrollView`.
    /// Prevent top-bounce jitter by keeping the navigation bar height constant (`.inline`),
    /// fixing filter-bar height (`44pt`), and giving `WorkShelf` rows deterministic heights.
    func shelfTopBar<Bar: View>(@ViewBuilder content: () -> Bar) -> some View {
        self
            .safeAreaBar(edge: .top, spacing: 0, content: content)
            .scrollEdgeEffectStyle(.soft, for: .top)
    }

    func horizontalShelfScrolling() -> some View {
        self.fixedSize(horizontal: false, vertical: true)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .scrollIndicators(.hidden)
    }

    @ViewBuilder func singleFingerScrollPan() -> some View {
        #if canImport(UIKit)
        background(PinchableScrollPanLimit().allowsHitTesting(false))
        #else
        self
        #endif
    }

    @ViewBuilder func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder func plainTextInput() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        autocorrectionDisabled()
        #endif
    }
}

enum TQ {
    enum Spacing {
        static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16
        static let sheetInset: CGFloat = 20, cardSpacing: CGFloat = 16
        static let xl: CGFloat = 24, xxl: CGFloat = 32, section: CGFloat = 40
    }
    enum Radius {
        static let poster: CGFloat = 12, still: CGFloat = 16, season: CGFloat = 16, card: CGFloat = 22
    }
}

#if canImport(UIKit)
private struct PinchableScrollPanLimit: UIViewRepresentable {
    func makeUIView(context: Context) -> LockView { LockView() }
    func updateUIView(_ view: LockView, context: Context) { view.apply() }

    final class LockView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        func apply() {
            var ancestor = superview
            while let view = ancestor {
                if let scrollView = view as? UIScrollView {
                    scrollView.panGestureRecognizer.maximumNumberOfTouches = 1
                    return
                }
                ancestor = view.superview
            }
        }
    }
}
#endif

private struct DesignSystemPreview: View {
    @State private var score = "85.5"
    @State private var progress = 12
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:TQ.Spacing.l) {
                TQSectionHeader("季与特别篇",detail:"8 项")
                TQScoreField(text:$score,label:"本季评分")
                TQCounter(title:"本季进度",value:$progress,range:0...24,unit:"集",total:24)
                TQBanner(kind:.warning,message:"请先修正评分")
                TQStatusPill(status:"观看中",compact:true)
            }.tqCard()
        }.padding()
    }
}

#Preview("浅色") { DesignSystemPreview().preferredColorScheme(.light) }
#Preview("深色") { DesignSystemPreview().preferredColorScheme(.dark) }
#Preview("降低透明度") { DesignSystemPreview().environment(\.tqOpaqueGlassPreview,true) }
#Preview("辅助字号") { DesignSystemPreview().environment(\.dynamicTypeSize,.accessibility5) }
