import Testing

@testable import Mull

@Suite struct PercentTests {
  @Test func sharesRoundToWholePercents() {
    #expect(Percent.number(0.426) == 43)
    #expect(Percent.number(0.005) == 1)
    #expect(Percent.number(1) == 100)
  }

  /// A space before the sign, as French writes it.
  @Test func theTextHasASpaceBeforeTheSign() {
    #expect(Percent.text(0.25) == "25 %")
    #expect(Percent.text(0) == "0 %")
  }
}
