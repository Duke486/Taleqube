import SwiftUI

enum ShelfLayout {
    static let pageInset: CGFloat = 20
    static let sectionSpacing: CGFloat = 24
    static let controlSpacing: CGFloat = 12
    static let cardSpacing: CGFloat = 16
    static let minimumHitSize: CGFloat = 44
}

extension View {
    /// Register custom column headers with the scroll edge so the system's
    /// variable blur includes the status-bar safe area and fades into content.
    func shelfTopBar<Bar: View>(@ViewBuilder content: () -> Bar) -> some View {
        self
            .safeAreaBar(edge: .top, spacing: 0, content: content)
            .scrollEdgeEffectStyle(.soft, for: .top)
    }

    func horizontalShelfScrolling() -> some View {
        self.fixedSize(horizontal:false,vertical:true)
            .scrollBounceBehavior(.basedOnSize,axes:.vertical)
            .scrollIndicators(.hidden)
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

// Shared native Liquid Glass surfaces for the workspace and sheets.
struct GlassPanel: ViewModifier {
    var cornerRadius: CGFloat
    var interactive: Bool

    func body(content: Content) -> some View {
        content.tqGlass(interactive: interactive, in: .rect(cornerRadius: cornerRadius))
    }
}

extension View {
    func glassPanel(cornerRadius: CGFloat = 24, interactive: Bool = false) -> some View {
        modifier(GlassPanel(cornerRadius: cornerRadius, interactive: interactive))
    }
}

struct WorkspaceBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
            if !reduceTransparency {
                RadialGradient(colors:[.indigo.opacity(scheme == .dark ? 0.16 : 0.07),.clear],
                               center:.topLeading,startRadius:0,endRadius:780)
                RadialGradient(colors:[.cyan.opacity(scheme == .dark ? 0.08 : 0.04),.clear],
                               center:.trailing,startRadius:0,endRadius:600)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
