import SwiftUI

struct TQScoreField: View {
    @Binding var text: String
    let label: String
    var inheritsScore = false
    var inheritedScore: Double?
    @Environment(\.browserTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @FocusState private var focused: Bool
    @State private var editing = false
    private var number: Double { PercentRating.storedValue(text).map(PercentRating.displayValue) ?? 0 }
    private var displayedScore: String? {
        if !text.isEmpty { return text }
        return inheritsScore ? inheritedScore?.formatted(.number.precision(.fractionLength(0...1))) : nil
    }
    private var inheritedHint: String? {
        guard inheritsScore else { return nil }
        return "继承整部评分 · " + (inheritedScore?.formatted(.number.precision(.fractionLength(0...1))) ?? "未评分")
    }
    private var invalid: Bool { !text.isEmpty && !(number > 0 && number <= 100) }

    var body: some View {
        Button { editing = true } label: {
            HStack {
                Image(systemName: "star.fill").foregroundStyle(theme?.accent.color ?? .accentColor)
                Text(displayedScore ?? "未评分")
                    .foregroundStyle(displayedScore == nil ? Color.secondary : .primary)
                    .font(.system(.title, design: .rounded).weight(.semibold)).monospacedDigit()
                if displayedScore != nil { Text("/ 100").font(.footnote).foregroundStyle(.secondary) }
            }
            .padding(.horizontal, 12).frame(minHeight: 52)
            .background(theme?.raised.color ?? Color(.secondarySystemFill), in: .rect(cornerRadius: 14))
            .overlay { if invalid { RoundedRectangle(cornerRadius: 14).stroke(.red) } }
        }
        .buttonStyle(.plain).sensoryFeedback(.selection,trigger:text).accessibilityLabel(label)
        .accessibilityValue(text.isEmpty ? inheritedHint ?? "未评分" : text)
        .accessibilityAdjustableAction { direction in
            let startingScore = text.isEmpty && inheritsScore ? inheritedScore ?? 0 : number
            text = String(Int(min(100, max(1, startingScore + (direction == .increment ? 1 : -1)))))
        }
        .popover(isPresented: $editing) {
            VStack(spacing: 12) {
                TextField("未评分", text: $text)
                    .font(.system(.largeTitle, design: .rounded)).monospacedDigit()
                    .multilineTextAlignment(.center).keyboardType(.decimalPad)
                    .focused($focused).accessibilityLabel(label)
                if let inheritedHint { Text(inheritedHint).font(.footnote) }
                Slider(value: Binding(get: { min(100, max(0, number)) },
                                      set: { text = $0 == 0 ? "" : String(Int($0)) }), in: 0...100, step: 1)
                    .accessibilityLabel(label)
                HStack(spacing: 6) {
                    ForEach([60, 70, 80, 90, 100], id: \.self) { score in
                        Button {
                            focused = false; text = String(score)
                        } label: {
                            Text(String(score))
                                .font(.subheadline.weight(.medium)).monospacedDigit()
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .background(Color(.secondarySystemFill), in: Capsule())
                                .frame(minHeight: 44).contentShape(.rect)
                        }
                    }
                }.buttonStyle(.plain)
                HStack {
                    Button("清除评分") { text = ""; editing = false }
                    Spacer()
                    Button("完成") { editing = false }.disabled(invalid)
                }.frame(minHeight:44)
                if invalid { Text("请输入大于 0、不超过 100 的评分。").font(.footnote).foregroundStyle(.red) }
            }
            .padding().frame(minWidth: 280)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focused = false }
                }
            }
            .presentationDetents([.height(280), .large])
            .presentationCompactAdaptation(sizeClass == .compact ? .sheet : .popover)
            .onAppear { if sizeClass != .compact { focused = true } }
        }
    }
}
