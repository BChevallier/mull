import Foundation
import Testing

@testable import Mull

@Suite struct CoverRefreshTests {
  private let url = URL(string: "https://example.com/cover.jpg")!

  @Test func nothingShownLoadsTheCover() {
    for refresh in CoverRefresh.allCases {
      #expect(refresh.step(url: url, isShowing: false) == .load(url))
    }
  }

  /// After "Change Cover…" the pane, Library cards and the wall's slots load the new address,
  /// even while they show the old picture.
  @Test func aChangedCoverLoadsEverywhere() {
    for refresh in CoverRefresh.allCases {
      #expect(refresh.step(url: url, isShowing: true) == .load(url))
    }
  }

  /// A collection's slot loads its new cover; without a URL it keeps the old one.
  @Test func onEveryChangeReloads() {
    #expect(CoverRefresh.onEveryChange.step(url: url, isShowing: true) == .load(url))
    #expect(CoverRefresh.onEveryChange.step(url: nil, isShowing: true) == .keep)
  }

  /// A voice's picture reloads, and goes back to initials when the picture is gone.
  @Test func clearingWithoutURLReloadsAndClears() {
    #expect(CoverRefresh.clearingWithoutURL.step(url: url, isShowing: true) == .load(url))
    #expect(CoverRefresh.clearingWithoutURL.step(url: nil, isShowing: true) == .clear)
    #expect(CoverRefresh.clearingWithoutURL.step(url: nil, isShowing: false) == .clear)
  }
}
