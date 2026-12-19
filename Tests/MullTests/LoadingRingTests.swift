import Testing

@testable import Mull

/// The search field's ring: erased from the top, clockwise, back to the top; then drawn again
/// in the same order.
struct LoadingRingTests {
  @Test func startsWhole() {
    #expect(LoadingRing.shown(at: 0) == 0...1)
  }

  @Test func erasesClockwiseFromTheTop() {
    #expect(LoadingRing.shown(at: 0.25) == 0.5...1)
  }

  @Test func isGoneHalfway() {
    let shown = LoadingRing.shown(at: 0.5)
    #expect(shown.upperBound - shown.lowerBound == 0)
  }

  @Test func redrawsClockwiseFromTheTop() {
    #expect(LoadingRing.shown(at: 0.75) == 0...0.5)
  }

  @Test func repeatsEndlessly() {
    #expect(LoadingRing.shown(at: 3.25) == LoadingRing.shown(at: 0.25))
  }
}
