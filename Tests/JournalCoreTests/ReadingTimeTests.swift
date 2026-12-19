import Foundation
import Testing

@testable import JournalCore

@Suite struct ReadingTimeModelTests {
  @Test(
    arguments: [
      (300, nil, 238, 378),  // 300 pages × 300 words / 238 wpm
      (nil, 4_200, 238, 18),
      (nil, 4_200, 420, 10),
      (nil, 50, 238, 1),  // at least a minute
      (200, 9_999, 300, 200),  // pages win: words-per-page is the book's measure
    ] as [(Int?, Int?, Int, Int)])
  func minutesFromLengthAndSpeed(pages: Int?, words: Int?, speed: Int, minutes: Int) {
    #expect(ReadingTime.minutes(pages: pages, words: words, wordsPerMinute: speed) == minutes)
  }

  @Test func nothingToGoOn() {
    #expect(ReadingTime.minutes(pages: nil, words: nil, wordsPerMinute: 238) == nil)
    #expect(ReadingTime.minutes(pages: 0, words: nil, wordsPerMinute: 238) == nil)
  }
}

@MainActor
@Suite struct PersonalReadingTimeTests {
  private func book(_ journal: Journal, pages: Int?) throws -> LoggedItem {
    try journal.logItem(
      Candidate(
        title: "A book", creator: nil, mediaType: .book, year: nil, coverURL: nil,
        sourceURL: nil, externalID: UUID().uuidString, pageCount: pages))
  }

  @Test func defaultSpeedIsTheAverage() throws {
    #expect(try makeJournal().readingSpeed() == 238)
  }

  @Test func booksAndArticlesGetHoursFromTheirLengthAtMySpeed() throws {
    let journal = try makeJournal()
    let book = try book(journal, pages: 300)
    let article = try journal.logItem(
      Candidate(
        title: "An essay", creator: nil, mediaType: .article, year: nil, coverURL: nil,
        sourceURL: nil, externalID: "e", wordCount: 4_200))

    #expect(book.durationMinutes == 378)
    #expect(book.pageCount == 300)
    #expect(article.durationMinutes == 18)
    #expect(article.wordCount == 4_200)
  }

  @Test func changingMySpeedRecomputesEverythingNotTypedByHand() throws {
    let journal = try makeJournal()
    let computed = try book(journal, pages: 300)
    let typed = try book(journal, pages: 300)
    try journal.setDuration(of: typed.id, minutes: 600)

    try journal.setReadingSpeed(300)

    let items = try journal.items()
    #expect(items.first { $0.id == computed.id }?.durationMinutes == 300)
    #expect(items.first { $0.id == typed.id }?.durationMinutes == 600)
    #expect(try journal.readingSpeed() == 300)
  }

  @Test func editingPagesRecomputesAndClearsTheTypedLength() throws {
    let journal = try makeJournal()
    let item = try book(journal, pages: nil)
    try journal.setDuration(of: item.id, minutes: 600)

    try journal.setPageCount(of: item.id, to: 238)

    let updated = try #require(try journal.items().first)
    #expect(updated.pageCount == 238)
    #expect(updated.durationMinutes == 300)
  }

  @Test func podcastLengthsAreNeverRecomputed() throws {
    let journal = try makeJournal()
    _ = try journal.logItem(
      Candidate(
        title: "Ep", creator: nil, mediaType: .podcastEpisode, year: nil, coverURL: nil,
        sourceURL: nil, externalID: "p", durationMinutes: 90))

    try journal.setReadingSpeed(500)

    #expect(try journal.items().first?.durationMinutes == 90)
  }

  @Test func speedAndLengthsSurviveABackup() throws {
    let journal = try makeJournal()
    let item = try book(journal, pages: 300)
    try journal.setReadingSpeed(300)
    let data = try journal.backupData()

    let restored = try makeJournal()
    try restored.restore(from: data)

    #expect(try restored.readingSpeed() == 300)
    let copy = try #require(try restored.items().first { $0.id == item.id })
    #expect(copy.pageCount == 300)
    #expect(copy.durationMinutes == 300)
  }
}

@Suite struct TypedLengthTests {
  @Test(arguments: [
    ("90", 90), ("90 min", 90), ("1h 30", 90), ("1 h 30 min", 90), ("1:30", 90), ("6 h", 360),
    ("2.5h", 150), (" 45m ", 45),
  ])
  func readsTypedLengths(text: String, minutes: Int) {
    #expect(ReadingTime.minutes(typed: text) == minutes)
  }

  @Test(arguments: ["", "soon", "0", "-5"])
  func rejectsNonsense(text: String) {
    #expect(ReadingTime.minutes(typed: text) == nil)
  }

  /// Arabic-Indic and full-width digits, numbers too large for an Int and lengths beyond any
  /// real work are unreadable, not a crash.
  @Test(arguments: [
    "٣٠", "９０", "٣٠ min", "١:٣٠", "١h", "99999999999999999999", "99999999999999999999:30",
    "1:99999999999999999999", "99999999999999999999h", "99999999999999999999.5h",
    "1h 99999999999999999999", "100001",
  ])
  func rejectsDigitsItCantRead(text: String) {
    #expect(ReadingTime.minutes(typed: text) == nil)
  }

  @Test func readsTheLongestLength() {
    #expect(ReadingTime.minutes(typed: "100000") == 100_000)
  }
}

@Suite struct HugeLengthTests {
  @Test func hugePageAndWordCountsDontOverflow() {
    #expect(ReadingTime.minutes(pages: Int.max, words: nil, wordsPerMinute: 238) != nil)
    #expect(ReadingTime.minutes(pages: nil, words: Int.max, wordsPerMinute: 1) != nil)
  }

  @MainActor @Test func outOfRangeLengthsAreRejectedLikeOtherNonsense() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(
      Candidate(
        title: "A book", creator: nil, mediaType: .book, year: nil, coverURL: nil,
        sourceURL: nil, externalID: "b", pageCount: 100))
    try journal.setPageCount(of: item.id, to: 100_001)
    #expect(try journal.items().first?.pageCount == nil)
    try journal.setWordCount(of: item.id, to: 10_000_001)
    #expect(try journal.items().first?.wordCount == nil)
    try journal.setDuration(of: item.id, minutes: 100_001)
    #expect(try journal.items().first?.durationMinutes == nil)

    try journal.setPageCount(of: item.id, to: 100_000)
    try journal.setWordCount(of: item.id, to: 10_000_000)
    #expect(try journal.items().first?.pageCount == 100_000)
    #expect(try journal.items().first?.wordCount == 10_000_000)
  }

  /// A huge length saved before lengths were capped counts as the longest one allowed, so the
  /// Library and stats still add up instead of crashing.
  @MainActor @Test func aHugeStoredLengthDoesntBreakTotals() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    for id in ["a", "b"] {
      _ = try journal.logItem(
        Candidate(
          title: id, creator: "Same", mediaType: .podcastEpisode, year: nil, coverURL: nil,
          sourceURL: nil, externalID: id, durationMinutes: Int.max / 2 + 1))
    }

    let sections = try journal.gallery(columns: 4)
    #expect(sections.contains { $0.totalMinutes == 200_000 })
    let stats = try journal.stats(period: .allTime)
    #expect(stats.totalMinutes == 200_000)
    #expect(try journal.minutesByMedia(inYearOf: clock.now)[.podcastEpisode] == 200_000)
    _ = try journal.stats(period: .allTime, mediaType: .podcastEpisode)
  }
}
