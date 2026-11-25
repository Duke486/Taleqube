import SwiftUI

struct TQPlatformMark: View {
    let platform: Catalog
    var size: CGFloat = 20
    var body: some View {
        Image("Platform-" + platform.rawValue).resizable().scaledToFit().frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
