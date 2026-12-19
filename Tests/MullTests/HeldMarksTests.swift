import Foundation
import Testing

@testable import Mull

/// A slot's gold frame and stars stay as they were while its pane is open, and show once it
/// closes or another slot is chosen.
@Suite struct HeldMarksTests {
  private let tesla = UUID()
  private let nvidia = UUID()
  private let plain = SlotMarks(hasTakeaway: false, rating: nil)
  private let marked = SlotMarks(hasTakeaway: true, rating: 4)

  @Test func theOpenSlotKeepsItsMarksAsTheyWereWhenOpened() {
    var held = HeldMarks()
    held.hold(tesla, plain)

    #expect(held.marks(of: tesla, now: marked) == plain)
    #expect(held.marks(of: nvidia, now: marked) == marked)
  }

  @Test func closingThePaneShowsTheNewMarksAndSaysWhichChanged() {
    var held = HeldMarks()
    held.hold(tesla, plain)

    let changed = held.release(keeping: nil, now: [tesla: marked])

    #expect(changed == [tesla])
    #expect(held.marks(of: tesla, now: marked) == marked)
  }

  @Test func switchingSlotsReleasesTheFirstAndHoldsTheSecond() {
    var held = HeldMarks()
    held.hold(tesla, plain)
    held.hold(nvidia, plain)

    let changed = held.release(keeping: nvidia, now: [tesla: marked, nvidia: marked])

    #expect(changed == [tesla])
    #expect(held.marks(of: nvidia, now: marked) == plain)
  }

  @Test func nothingWrittenMeansNothingToShow() {
    var held = HeldMarks()
    held.hold(tesla, marked)

    #expect(held.release(keeping: nil, now: [tesla: marked]).isEmpty)
  }

  /// Opened again before it was let go: what it showed when first opened still holds.
  @Test func holdingAgainKeepsTheFirstMarks() {
    var held = HeldMarks()
    held.hold(tesla, plain)
    held.hold(tesla, marked)

    #expect(held.marks(of: tesla, now: marked) == plain)
  }
}
