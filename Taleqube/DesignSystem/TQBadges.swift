import SwiftUI

struct TQStatusPill: View {
    let status: String
    var compact = false
    var isBook = false
    @Environment(\.colorScheme) private var scheme
    private var label: String {
        switch status {
        case "进行中", "观看中", "阅读中": isBook ? "在读" : "在看"
        case "已完成", "已观看", "已完结": "完成"
        case "计划中": "计划"
        case "已暂停": "搁置"
        case "已放弃": "放弃"
        case "重温中": "重温"
        case "已评分": "评分"
        default: String(status.prefix(2))
        }
    }
    var body: some View {
        let appearance = StatusAppearance(status)
        let ink = appearance.ink(dark: scheme == .dark)
        Text(compact ? label : status)
            .font((compact ? Font.caption2 : Font.caption).weight(.semibold)).lineLimit(1)
            .padding(.horizontal, compact ? 7 : 8).padding(.vertical, compact ? 3 : 4)
            .frame(minHeight: compact ? 20 : nil)
            .foregroundStyle(ink)
            .background(appearance.fill(dark: scheme == .dark), in: Capsule())
            .overlay { Capsule().strokeBorder(ink.opacity(0.18), lineWidth: 0.5) }
            .accessibilityLabel(status)
    }
}

struct TQScoreBadge: View {
    let score: Double
    let label: String
    var body: some View {
        Label(score.formatted(.number.precision(.fractionLength(0...1))), systemImage: "star.fill")
            .font(.caption2.bold()).monospacedDigit().foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .frame(minHeight: 20)
            .background(.black.opacity(0.78), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5) }
            .accessibilityLabel(label)
    }
}
