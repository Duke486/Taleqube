import SwiftUI

struct TQCounter: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    let unit: String
    var total: Int?

    var body: some View {
        VStack(spacing:6) {
            ViewThatFits(in:.horizontal) {
                HStack(spacing:12) {
                    Text(title).font(.subheadline)
                    Spacer(minLength:4)
                    controls
                }
                VStack(alignment:.leading,spacing:4) {
                    Text(title).font(.subheadline)
                    controls
                }
            }
            if let total, total > 0 {
                ProgressView(value:Double(min(value,total)),total:Double(total))
            }
        }
    }

    private var controls: some View {
        let digits = String(repeating:"0",count:max(2,String(max(value,0)).count))
        return HStack(spacing:0) {
            stepButton(-1)
            Text(digits)
                .font(.body.monospacedDigit())
                .padding(.horizontal,4)
                .frame(minHeight:44)
                .hidden()
                .accessibilityHidden(true)
                .overlay {
                    TextField("0",value:Binding(get:{ value },set:{ value = min(range.upperBound,max(range.lowerBound,$0)) }),format:.number.grouping(.never))
                        .keyboardType(.numberPad).font(.body.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth:.infinity,minHeight:44)
                        .accessibilityLabel(title)
                }
            Text(total.map { "/ \($0) " + unit } ?? unit)
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize().padding(.leading,4)
            stepButton(1)
        }
        .padding(.horizontal,2)
        .background(Color.secondary.opacity(0.09),in:Capsule())
        .fixedSize()
    }

    private func stepButton(_ step: Int) -> some View {
        Button { value += step } label: {
            Image(systemName:step < 0 ? "minus" : "plus")
                .font(.subheadline.weight(.semibold)).frame(width:44,height:44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless).buttonRepeatBehavior(.enabled)
        .disabled(step < 0 ? value <= range.lowerBound : value >= range.upperBound).accessibilityLabel((step < 0 ? "减少" : "增加") + title)
        .sensoryFeedback(.selection, trigger: value)
    }
}
