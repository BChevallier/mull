import CoreGraphics
import JournalCore
import Testing

@testable import Mull

@Suite struct PieHitTests {
  // 200×200 donut, hole 58 %: the ring runs from radius 58 to 100 around (100, 100).
  private let size = CGSize(width: 200, height: 200)
  private let slices: [(MediaType, Int)] = [(.podcastEpisode, 25), (.book, 75)]

  @Test(arguments: [
    // 3 o'clock is the end of the first quarter, still podcasts.
    (CGPoint(x: 180, y: 99), MediaType.podcastEpisode as MediaType?),
    (CGPoint(x: 100, y: 180), .book),  // 6 o'clock
    (CGPoint(x: 20, y: 100), .book),  // 9 o'clock
    (CGPoint(x: 100, y: 100), nil),  // the hole
    (CGPoint(x: 2, y: 2), nil),  // corner, outside the ring
  ])
  func findsTheSliceUnderAClick(point: CGPoint, expected: MediaType?) {
    #expect(PieHit.medium(at: point, in: size, innerRatio: 0.58, slices: slices) == expected)
  }
}
