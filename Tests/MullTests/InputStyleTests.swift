import Testing

@testable import Mull

/// Touch has no hover and double-click is awkward, so hidden controls must show up on iPhone.
@Suite struct InputStyleTests {
  @Test func withAPointerTheRemoveButtonWaitsForHoverOrFocus() {
    let style = InputStyle.pointer
    #expect(!style.showsRemove(hovered: false, focused: false))
    #expect(style.showsRemove(hovered: true, focused: false))
    #expect(style.showsRemove(hovered: false, focused: true))
  }

  @Test func onTouchTheRemoveButtonIsAlwaysThere() {
    #expect(InputStyle.touch.showsRemove(hovered: false, focused: false))
  }

  @Test func editingStartsWithADoubleClickOrASingleTap() {
    #expect(InputStyle.pointer.tapsToEdit == 2)
    #expect(InputStyle.touch.tapsToEdit == 1)
  }

  @Test func touchTargetsReachAtLeast44PointsWithoutTakingLayoutSpace() {
    // The × is drawn at 24 pt everywhere; on touch its hit area reaches past it.
    #expect(24 + 2 * InputStyle.touch.removeHitOutset >= 44)
    #expect(InputStyle.pointer.removeHitOutset == 0)
  }

  @Test func theCurrentStyleFollowsThePlatform() {
    #if os(macOS)
      #expect(InputStyle.current == .pointer)
    #else
      #expect(InputStyle.current == .touch)
    #endif
  }
}
