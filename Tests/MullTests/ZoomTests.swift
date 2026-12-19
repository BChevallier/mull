import Testing

@testable import Mull

@Suite struct ZoomTests {
  @Test func stepsByATenth() {
    #expect(Zoom.next(from: 1.0, in: 1) == 1.1)
    #expect(Zoom.next(from: 1.0, in: -1) == 0.9)
  }

  @Test func staysWithinRange() {
    #expect(Zoom.next(from: 2.0, in: 1) == 2.0)
    #expect(Zoom.next(from: 0.7, in: -1) == 0.7)
  }
}
