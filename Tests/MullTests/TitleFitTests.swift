import Testing

@testable import Mull

/// Card titles shrink just enough that their longest word fits on a line, instead of breaking
/// mid-word ("Schachnovel/le").
@Suite struct TitleFitTests {
  @Test func aTitleWhoseWordsFitKeepsItsSize() {
    #expect(TitleFit.scale(longestWord: 70, available: 80) == 1)
  }

  @Test func aLongWordShrinksTheTitleToFit() {
    #expect(TitleFit.scale(longestWord: 100, available: 80) == 0.8)
  }

  @Test func neverSmallerThanThreeQuarters() {
    #expect(TitleFit.scale(longestWord: 300, available: 80) == 0.75)
  }

  @Test func beforeMeasuringNothingShrinks() {
    #expect(TitleFit.scale(longestWord: 0, available: 0) == 1)
  }

  @Test func theLongestWordIsFoundBetweenSpacesAndHyphens() {
    #expect(TitleFit.longestWord(in: "Schachnovelle Zweig") == "Schachnovelle")
    #expect(TitleFit.longestWord(in: "Marc-Uwe Kling") == "Kling")
  }
}
