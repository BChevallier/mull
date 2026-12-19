import SwiftUI

/// Side by side on a Mac or iPad, stacked on an iPhone (compact width).
struct AdaptiveStack<Content: View>: View {
  var spacing: CGFloat
  @ViewBuilder var content: Content
  @Environment(\.horizontalSizeClass) private var sizeClass

  var body: some View {
    let layout =
      sizeClass == .compact
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
      : AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
    layout { content }
  }
}
