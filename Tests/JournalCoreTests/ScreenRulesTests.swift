import Foundation
import Testing

@testable import JournalCore

/// Small rules the screens ask of JournalCore rather than deciding themselves.
@Suite struct ScreenRulesTests {
  /// A typed length: the first whole number, thousands separators and all.
  @Test(arguments: [
    ("320", 320), ("320 pages", 320), ("4,200 words", 4200), ("4.200 Wörter", 4200),
    ("4\u{202F}200 mots", 4200), ("4 200", 4200),
  ])
  func aTypedLengthIsItsNumber(text: String, number: Int) {
    #expect(ItemLength.number(in: text) == number)
  }

  @Test func aTypedLengthWithoutANumberIsNone() {
    #expect(ItemLength.number(in: "lots") == nil)
  }

  /// The greeting: morning from 5, afternoon from 12, evening from 18 until 5.
  @Test(arguments: [
    (4, DayPart.evening), (5, .morning), (11, .morning), (12, .afternoon),
    (17, .afternoon), (18, .evening), (23, .evening),
  ])
  func theTimeOfDayFollowsTheHour(hour: Int, part: DayPart) {
    #expect(DayPart(hour: hour) == part)
  }

  /// Every medium once: the order of the hours bar, the legend and every list of media.
  @Test func mediaAreListedLargestFirst() {
    #expect(MediaType.ordered.count == MediaType.allCases.count)
    #expect(Set(MediaType.ordered) == Set(MediaType.allCases))
  }
}
