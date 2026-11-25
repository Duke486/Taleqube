import SwiftUI

struct TQBanner: View {
    enum Kind {
        case info, success, warning, error
        var color: Color {
            switch self { case .info: .accentColor; case .success: .green; case .warning: .orange; case .error: .red }
        }
        var symbol: String {
            switch self {
            case .info: "info.circle.fill"
            case .success: "checkmark.circle.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .error: "xmark.octagon.fill"
            }
        }
    }
    let kind: Kind
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    var isWorking = false

    var body: some View {
        AdaptiveControls {
            HStack(alignment: .firstTextBaseline) {
                if isWorking { ProgressView() }
                else { Image(systemName: kind.symbol).foregroundStyle(kind.color) }
                Text(message).font(.callout).textSelection(.enabled)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).frame(minHeight: 44)
            }
        }.padding(12).background(kind.color.opacity(0.12), in: .rect(cornerRadius: 16))
    }
}
