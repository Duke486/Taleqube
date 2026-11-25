import SwiftUI

struct TQSectionHeader<Accessory: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let accessory: () -> Accessory
    init(_ title: String, detail: String? = nil, @ViewBuilder accessory: @escaping () -> Accessory = { EmptyView() }) {
        self.title = title
        self.detail = detail
        self.accessory = accessory
    }
    var body: some View {
        AdaptiveControls {
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            accessory()
        }
    }
}

extension View {
    func tqCard(_ fill: Color = Color(.secondarySystemBackground)) -> some View {
        padding(TQ.Spacing.l).frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: .rect(cornerRadius: TQ.Radius.card))
            .overlay { RoundedRectangle(cornerRadius: TQ.Radius.card).strokeBorder(.primary.opacity(0.06), lineWidth: 0.5) }
    }
}

enum TQ {
    enum Spacing {
        static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 12, l: CGFloat = 16
        static let xl: CGFloat = 24, xxl: CGFloat = 32, section: CGFloat = 40
    }
    enum Radius {
        static let poster: CGFloat = 12, still: CGFloat = 14, season: CGFloat = 16, card: CGFloat = 20
    }
}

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
