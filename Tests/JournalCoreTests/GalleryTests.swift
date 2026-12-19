import Foundation
import Testing

@testable import JournalCore

private let day: TimeInterval = 86_400
private let hour: TimeInterval = 3_600

@MainActor
private func utcJournal(clock: FakeClock) throws -> Journal {
  var utc = Calendar(identifier: .gregorian)
  utc.timeZone = TimeZone(identifier: "UTC")!
  return try Journal(location: .inMemory, now: { clock.now }, calendar: utc)
}

private func candidate(_ title: String, _ type: MediaType = .book, minutes: Int? = nil)
  -> Candidate
{
  Candidate(
    title: title, creator: nil, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
    externalID: "test:\(title)", durationMinutes: minutes)
}

@MainActor
@discardableResult
private func log(
  _ title: String, rated rating: Int? = nil, type: MediaType = .book, minutes: Int? = nil,
  in journal: Journal
) throws -> LoggedItem {
  let item = try journal.logItem(candidate(title, type, minutes: minutes))
  if let rating {
    var reflection = try journal.savedReflection(for: item.id)
    reflection.rating = rating
    try journal.saveReflection(reflection, for: item.id)
  }
  return item
}

// 2027-01-15 08:00 UTC
private let start = Date(timeIntervalSince1970: 1_800_000_000)

@MainActor
@Suite struct HighlightsTests {
  @Test func onlyWellRatedItemsOlderThanThirtyDays() throws {
    let clock = FakeClock(start)
    let journal = try utcJournal(clock: clock)
    for n in 0..<4 { try log("Loved \(n)", rated: 4 + n % 2, in: journal) }
    try log("Meh", rated: 3, in: journal)
    try log("Unrated", in: journal)
    clock.advance(by: 40 * day)
    try log("Recent and loved", rated: 5, in: journal)

    let picks = try journal.highlights(count: 4)

    #expect(Set(picks.map(\.title)) == ["Loved 0", "Loved 1", "Loved 2", "Loved 3"])
  }

  @Test func hiddenWhenTheRowCannotBeFilled() throws {
    let clock = FakeClock(start)
    let journal = try utcJournal(clock: clock)
    for n in 0..<3 { try log("Loved \(n)", rated: 5, in: journal) }
    clock.advance(by: 40 * day)

    #expect(try journal.highlights(count: 4).isEmpty)
  }

  @Test func stableWithinSixHoursAndChangingAcrossWindows() throws {
    let clock = FakeClock(start)
    let journal = try utcJournal(clock: clock)
    for n in 0..<20 { try log("Loved \(n)", rated: 5, in: journal) }
    clock.advance(by: 40 * day)
    // Move to the start of a 6-hour window, then stay inside it.
    let window = 6 * hour
    clock.now = Date(
      timeIntervalSince1970: (clock.now.timeIntervalSince1970 / window).rounded(.down) * window)

    let first = try journal.highlights(count: 4).map(\.id)
    clock.advance(by: 5 * hour)
    #expect(try journal.highlights(count: 4).map(\.id) == first)

    var seen: Set<[UUID]> = [first]
    for _ in 0..<6 {
      clock.advance(by: window)
      seen.insert(try journal.highlights(count: 4).map(\.id))
    }
    #expect(seen.count > 1)
  }
}

@MainActor
@Suite struct GalleryLayoutTests {
  @Test func highlightsAreTheSecondRow() throws {
    let clock = FakeClock(start)
    let journal = try utcJournal(clock: clock)
    for n in 0..<4 { try log("Old \(n)", rated: 5, in: journal) }
    clock.advance(by: 60 * day)  // a later month
    for n in 0..<10 {
      try log("New \(n)", in: journal)
      clock.advance(by: hour)
    }

    let sections = try journal.gallery(columns: 4)

    #expect(sections.map(\.kind.label) == ["month", "highlights", "month-continued", "month"])
    #expect(sections[0].items.count == 4)
    #expect(sections[0].totalCount == 10)
    #expect(sections[1].items.count == 4)
    #expect(
      sections[2].items.map(\.title) == ["New 5", "New 4", "New 3", "New 2", "New 1", "New 0"])
  }

  @Test func withoutHighlightsMonthsFollowEachOther() throws {
    let clock = FakeClock(start)
    let journal = try utcJournal(clock: clock)
    try log("October thing", in: journal)
    clock.advance(by: 40 * day)
    try log("November thing", minutes: 30, in: journal)
    try log("Another", minutes: 90, in: journal)

    let sections = try journal.gallery(columns: 4)

    #expect(sections.map(\.kind.label) == ["month", "month"])
    #expect(sections[0].totalMinutes == 120)
    #expect(sections[1].items.map(\.title) == ["October thing"])
  }

  @Test func filteringByMediaKeepsTheLayout() throws {
    let clock = FakeClock(start)
    let journal = try utcJournal(clock: clock)
    try log("A book", type: .book, in: journal)
    try log("A podcast", type: .podcastEpisode, in: journal)

    let sections = try journal.gallery(columns: 4, mediaType: .podcastEpisode)

    #expect(sections.flatMap(\.items).map(\.title) == ["A podcast"])
  }
}

@MainActor
@Suite struct TimeTakenInTests {
  @Test func minutesAddUpPerMediumForTheYear() throws {
    let clock = FakeClock(start)
    let journal = try utcJournal(clock: clock)
    try log("Book", type: .book, minutes: 300, in: journal)
    try log("Episode", type: .podcastEpisode, minutes: 117, in: journal)
    try log("Episode 2", type: .podcastEpisode, minutes: 60, in: journal)
    try log("No duration", type: .video, in: journal)

    let minutes = try journal.minutesByMedia(inYearOf: clock.now)

    #expect(minutes[.book] == 300)
    #expect(minutes[.podcastEpisode] == 177)
    #expect(minutes[.video] == nil)
  }

  @Test func durationsComeFromTheSources() async throws {
    let book = try #require(
      try await OpenLibrarySource(
        transport: FakeTransport(try fixture("openlibrary-schachnovelle-zweig"))
      ).search("Schachnovelle Zweig").first)
    let episode = try #require(
      try await ITunesPodcastSource(
        transport: FakeTransport(try fixture("itunes-acquired-tesla"))
      ).search("Acquired Tesla").first)

    #expect(book.pageCount == 88)  // hours follow from pages at the reader's speed
    #expect(episode.durationMinutes == 117)
  }

  @MainActor @Test func articlesGetAReadingTime() async throws {
    let words = Array(repeating: "word", count: 2_380).joined(separator: " ")
    let page = "<html><head><title>Long read</title></head><body><p>\(words)</p></body></html>"
    let resolver = LinkResolver(transport: RoutingTransport([("example.com", Data(page.utf8))]))

    let hit = try #require(await resolver.resolve("https://example.com/long").candidate)

    #expect(hit.wordCount == 2_380)
    let journal = try makeJournal()
    #expect(try journal.logItem(hit).durationMinutes == 10)  // 238 words per minute
  }
}
