import SwiftUI

/// Where the Mac page sits against the window's hidden title strip. The strip takes the
/// mouse (a drag there moves the window), so the page starts below it; once the page scrolls
/// under it, a translucent bar covers the strip.
enum TopBarLayout {
  /// The page's first row, from the window's top edge: under the strip, with room to breathe.
  static func contentTop(strip: CGFloat) -> CGFloat { strip + Theme.topBarGap }

  /// The page has scrolled `scrolled` points up from its resting place, under the strip.
  static func showsBar(scrolled: CGFloat) -> Bool { scrolled > Theme.topBarThreshold }

  /// The bar shows only while the pointer is at the top of the window (`pointer`: its distance
  /// from the window's top edge, `nil` when it's elsewhere) and the page is scrolled under the
  /// strip: out of the way the rest of the time, like the strip itself.
  static func showsBar(scrolled: CGFloat, pointer: CGFloat?, strip: CGFloat) -> Bool {
    guard strip > 0, let pointer, pointer < strip + Theme.topBarHoverMargin else { return false }
    return showsBar(scrolled: scrolled)
  }
}

/// The bar over the title strip: blurs what scrolls under it while the pointer is up there.
/// It never takes a click (the strip under it belongs to the window).
struct TopBar: View {
  let height: CGFloat
  let isShown: Bool

  var body: some View {
    Rectangle().fill(Theme.topBarMaterial)
      .overlay(Theme.topBarTint)
      .overlay(alignment: .bottom) { Theme.topBarEdge.frame(height: 1) }
      .frame(height: height)
      .opacity(isShown && height > 0 ? 1 : 0)
      .animation(.easeOut(duration: 0.2), value: isShown)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      // It covers the strip itself, which is outside the safe area.
      .ignoresSafeArea(.container, edges: .top)
  }
}
