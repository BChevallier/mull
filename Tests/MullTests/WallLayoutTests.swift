import Foundation
import Testing

@testable import Mull

@Suite struct WallLayoutTests {
  /// 366 pt: an iPhone 18 Pro's wall; 284 pt: Display Zoom (320 pt) less the wall's margins.
  @Test(arguments: [366, 284] as [CGFloat])
  func iPhoneFitsThreeCardsPerRow(width: CGFloat) {
    let side = Theme.wallCardSide(in: width, isCompact: true)
    #expect(3 * side + 2 * Theme.wallCardSpacing <= width)
    #expect(4 * side + 3 * Theme.wallCardSpacing > width)
  }

  @Test func macCardsKeepTheirSize() {
    #expect(Theme.wallCardSide(in: 366, isCompact: false) == Theme.wallCard)
    #expect(Theme.wallCardSide(in: 2000, isCompact: false) == Theme.wallCard)
  }

  @Test func aTinyWidthStillGivesACard() {
    #expect(Theme.wallCardSide(in: 0, isCompact: true) >= 1)
  }

  @Test func coverWritingFollowsTheCardsSide() {
    #expect(Theme.slotWriting(14, side: 120) == 14)
    #expect(Theme.slotWriting(14, side: 240) == 28)
    let iPhoneSide = Theme.wallCardSide(in: 366, isCompact: true)
    #expect(abs(Theme.slotWriting(14, side: iPhoneSide) / iPhoneSide - 14 / 120) < 1e-9)
  }
}

@Suite struct WallPlaceTests {
  @Test func theOpenWallKeepsItsPlace() {
    let navigation = Navigation()
    let wall = UUID()
    let slot = UUID()
    navigation.openWall = wall
    let place = navigation.wallPlace
    place.selected = slot
    place.top = slot
    navigation.openWall = wall
    #expect(navigation.wallPlace === place)
  }

  @Test func anotherWallStartsAtTheTop() {
    let navigation = Navigation()
    navigation.openWall = UUID()
    navigation.wallPlace.selected = UUID()
    navigation.wallPlace.top = UUID()
    navigation.openWall = UUID()
    #expect(navigation.wallPlace.selected == nil)
    #expect(navigation.wallPlace.top == nil)
  }

  @Test func closingAWallForgetsItsPlace() {
    let navigation = Navigation()
    navigation.openWall = UUID()
    navigation.wallPlace.selected = UUID()
    navigation.openWall = nil
    #expect(navigation.wallPlace.selected == nil)
  }
}
