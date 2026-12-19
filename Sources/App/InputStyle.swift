import SwiftUI

/// Mouse or finger. Controls that wait for hover on a Mac (the ×) are always shown on touch,
/// and editing in place starts with one tap instead of a double-click.
enum InputStyle: Equatable {
  case pointer
  case touch

  static var current: InputStyle {
    #if os(macOS)
      .pointer
    #else
      .touch
    #endif
  }

  func showsRemove(hovered: Bool, focused: Bool) -> Bool {
    self == .touch || hovered || focused
  }

  var tapsToEdit: Int { self == .touch ? 1 : 2 }

  /// How far the ×'s hit area reaches past its 24 pt glyph, so a finger gets Apple's 44 pt
  /// minimum without the × pushing its neighbours aside.
  var removeHitOutset: CGFloat { self == .touch ? 10 : 0 }

  /// Always-visible × on touch stay quiet so they don't clutter the pane.
  var removeOpacity: Double { self == .touch ? 0.55 : 1 }
}
