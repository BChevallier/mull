import Foundation
import Testing

@testable import JournalCore

@Suite struct ReadingTestScorerTests {
  @Test(arguments: [
    (400, 100.0, true as Bool?, ReadingTestResult.speed(240)),
    (400, 60.0, true, .speed(400)),
    (400, 100.0, false, .wrongAnswer),
    (400, 400.0, true, .implausible),  // 60 wpm: too slow to be reading normally
    (400, 20.0, true, .implausible),  // 1,200 wpm: skimmed
    (400, 0.0, true, .implausible),
    (400, 100.0, nil, .unsure),  // "I don't know": no speed, whatever the time
  ])
  func scores(words: Int, seconds: Double, correct: Bool?, expected: ReadingTestResult) {
    #expect(
      ReadingTest.score(words: words, seconds: seconds, answeredCorrectly: correct) == expected)
  }

  /// A speed typed in Settings counts only within the test's plausible range, 80 to 1,000.
  @Test(arguments: [
    ("238 words per minute", 238 as Int?),
    ("80", 80),
    ("1,000", 1_000),
    ("79", nil),
    ("1001", nil),
    ("fast", nil),
    ("", nil),
  ])
  func aTypedSpeed(text: String, expected: Int?) {
    #expect(ReadingTest.speed(typed: text) == expected)
  }

  @Test func thereAreTwoPassagesOfAboutFourHundredWords() {
    #expect(ReadingTest.passages.map(\.title) == [ReadingTest.passage.title, ReadingTest.u2.title])
    for passage in ReadingTest.passages {
      #expect((330...480).contains(passage.wordCount), "\(passage.title): \(passage.wordCount)")
      #expect(passage.choices.indices.contains(passage.correctChoice))
      #expect(passage.source != nil)
    }
  }

  @Test func theSecondIsNASAsU2CoverStory() {
    let passage = ReadingTest.u2
    #expect(
      passage.text.hasPrefix(
        "One of NASA's U-2 Research Airplanes, in use since 1956 in a continuing program to study gust-meteorological conditions"
      ))
    #expect(passage.text.contains("a civilian employed by the Lockheed Aircraft Corporation"))
    #expect(passage.source?.contains("May 5, 1960") == true)
    #expect(passage.choices[passage.correctChoice].contains("weather"))
  }

  @Test func retryingGivesTheOtherPassage() {
    #expect(ReadingTest.next(after: ReadingTest.passage).title == ReadingTest.u2.title)
    #expect(ReadingTest.next(after: ReadingTest.u2).title == ReadingTest.passage.title)
  }

  @Test func thePassageIsTheEndOfFeynmansAppendixF() {
    let passage = ReadingTest.passage
    #expect(passage.wordCount == 379)
    #expect(passage.text.hasPrefix("If a reasonable launch schedule is to be maintained"))
    #expect(
      passage.text.hasSuffix(
        "For a successful technology, reality must take precedence over public relations, for nature cannot be fooled."
      ))
    #expect(passage.source?.contains("Appendix F") == true)
  }

  @Test func itsQuestionCatchesSkimming() {
    let passage = ReadingTest.passage
    #expect(passage.choices.count >= 3)
    #expect(passage.choices.indices.contains(passage.correctChoice))
    #expect(passage.choices[passage.correctChoice].contains("percent"))
  }
}
