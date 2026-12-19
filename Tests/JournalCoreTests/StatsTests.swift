import Foundation
import Testing

@testable import JournalCore

/// Stats against a fixed UTC calendar; "now" is 15 Jan 2027.
@MainActor
struct StatsFixture {
  let clock = FakeClock()  // 2027-01-15 08:00 UTC
  let journal: Journal
  let today: Date

  init() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    calendar.firstWeekday = 2
    journal = try Journal(location: .inMemory, now: { [clock] in clock.now }, calendar: calendar)
    today = clock.now
  }

  /// Logs an entry `daysAgo` days before today.
  @discardableResult
  func log(
    _ title: String, _ type: MediaType?, minutes: Int? = nil, pages: Int? = nil,
    creator: String? = nil, daysAgo: Double = 0, rating: Int? = nil, takeaway: String = "",
    isFiction: Bool? = nil, genre: String? = nil
  ) throws -> LoggedItem {
    clock.now = today.addingTimeInterval(-daysAgo * 86_400)
    defer { clock.now = today }
    let item: LoggedItem
    if let type {
      item = try journal.logItem(
        Candidate(
          title: title, creator: creator, mediaType: type, year: nil, coverURL: nil,
          sourceURL: nil, externalID: UUID().uuidString, durationMinutes: minutes,
          pageCount: pages, isFiction: isFiction, genre: genre))
    } else {
      item = try journal.logItem(title: title)
    }
    var reflection = try journal.savedReflection(for: item.id)
    reflection.rating = rating
    if let index = reflection.fields.firstIndex(where: { $0.kind == .takeaway }) {
      reflection.fields[index].answer = takeaway
    }
    try journal.saveReflection(reflection, for: item.id)
    return item
  }
}

@MainActor
@Suite struct StatsOverviewTests {
  @Test func totalsAndHoursPerMedium() throws {
    let f = try StatsFixture()
    try f.log("Ep", .podcastEpisode, minutes: 90)
    try f.log("Ep 2", .podcastEpisode, minutes: 30)
    try f.log("Video", .video, minutes: 12)
    try f.log("No length", .video)
    try f.log("Typed", nil)

    let stats = try f.journal.stats(period: .allTime)

    #expect(stats.totalMinutes == 132)
    #expect(stats.entryCount == 5)
    #expect(stats.entriesWithoutLength == 2)
    #expect(stats.minutesByMedia == [.podcastEpisode: 120, .video: 12])
  }

  @Test func periodFiltersEntries() throws {
    let f = try StatsFixture()
    try f.log("This year", .video, minutes: 10, daysAgo: 5)  // 10 Jan 2027
    try f.log("Last December", .video, minutes: 20, daysAgo: 30)  // 16 Dec 2026
    try f.log("Two years ago", .video, minutes: 40, daysAgo: 700)

    try f.log("Last month", .video, minutes: 5, daysAgo: 20)  // 26 Dec 2026

    #expect(try f.journal.stats(period: .thisMonth).totalMinutes == 10)
    #expect(try f.journal.stats(period: .thisYear).totalMinutes == 10)
    #expect(try f.journal.stats(period: .allTime).totalMinutes == 75)
  }

  @Test func allTimeHasOneBarPerMonthSplitByMedium() throws {
    let f = try StatsFixture()
    try f.log("Jan book", .book, minutes: 60, daysAgo: 5)
    try f.log("Jan ep", .podcastEpisode, minutes: 30, daysAgo: 6)
    try f.log("Dec ep", .podcastEpisode, minutes: 45, daysAgo: 30)
    try f.log("Oct ep", .podcastEpisode, minutes: 15, daysAgo: 100)

    let stats = try f.journal.stats(period: .allTime)

    #expect(stats.barUnit == .month)
    #expect(stats.bars.count == 4)  // Oct, Nov (empty), Dec 2026, Jan 2027
    #expect(stats.bars.last?.minutes == [.book: 60, .podcastEpisode: 30])
    #expect(stats.bars[2].minutes == [.podcastEpisode: 45])
    #expect(stats.bars[1].minutes.isEmpty)
  }

  @Test func thisMonthHasOneBarPerDay() throws {
    let f = try StatsFixture()
    try f.log("Today", .video, minutes: 10)
    try f.log("Today too", .book, minutes: 20)
    try f.log("Two days ago", .video, minutes: 5, daysAgo: 2)

    let stats = try f.journal.stats(period: .thisMonth)

    #expect(stats.barUnit == .day)
    #expect(stats.bars.count == 15)  // 1–15 January
    #expect(stats.bars.last?.minutes == [.video: 10, .book: 20])
    #expect(stats.bars[12].minutes == [.video: 5])
  }

  @Test func reflectionRateCountsEntriesWithAWrittenTakeaway() throws {
    let f = try StatsFixture()
    try f.log("Kept", .book, takeaway: "Something")
    try f.log("Blank", .book, takeaway: "   ")
    try f.log("Empty", .video)
    try f.log("Kept too", .video, takeaway: "More")

    #expect(try f.journal.stats(period: .allTime).reflectionRate == 0.5)
  }

  @Test func ratingSpread() throws {
    let f = try StatsFixture()
    try f.log("a", .book, rating: 5)
    try f.log("b", .book, rating: 5)
    try f.log("c", .book, rating: 3)
    try f.log("d", .book)

    #expect(try f.journal.stats(period: .allTime).ratingCounts == [5: 2, 3: 1])
  }

  @Test func emptyJournal() throws {
    let stats = try StatsFixture().journal.stats(period: .thisYear)
    #expect(stats.entryCount == 0)
    #expect(stats.reflectionRate == nil)
  }
}

@MainActor
@Suite struct StatsPerMediumTests {
  @Test(arguments: [
    (MediaType.book, [199, 200, 399, 400, 699, 700], [1, 2, 2, 1]),
    (.podcastEpisode, [29, 30, 59, 60, 120, 121], [1, 2, 2, 1]),
    (.video, [9, 10, 29, 30, 59, 60], [1, 2, 2, 1]),
    (.article, [4, 5, 14, 15, 29, 30], [1, 2, 2, 1]),
  ])
  func lengthBucketsSuitEachMedium(type: MediaType, lengths: [Int], counts: [Int]) throws {
    let f = try StatsFixture()
    for length in lengths {
      if type == .book {
        try f.log("b\(length)", .book, pages: length)
      } else {
        try f.log("x\(length)", type, minutes: length)
      }
    }
    try f.log("unknown", type)

    let breakdown = try #require(try f.journal.stats(period: .allTime, mediaType: type).breakdown)

    #expect(breakdown.lengthBuckets.map(\.count) == counts)
    let shares = breakdown.lengthBuckets.map(\.share)
    // Shares are of the entries that have a length.
    #expect(shares == counts.map { Double($0) / Double(lengths.count) })
    #expect(breakdown.entriesWithoutLength == 1)
  }

  @Test func averageLengthAndPages() throws {
    let f = try StatsFixture()
    try f.log("a", .book, pages: 200)
    try f.log("b", .book, pages: 400)

    let breakdown = try #require(try f.journal.stats(period: .allTime, mediaType: .book).breakdown)

    #expect(breakdown.averagePages == 300)
    #expect(
      breakdown.averageMinutes == ReadingTime.minutes(pages: 300, words: nil, wordsPerMinute: 238))
  }

  @Test func topCreatorsByHours() throws {
    let f = try StatsFixture()
    try f.log("1", .podcastEpisode, minutes: 60, creator: "Acquired")
    try f.log("2", .podcastEpisode, minutes: 60, creator: "Acquired")
    try f.log("3", .podcastEpisode, minutes: 90, creator: "Huberman")
    try f.log("4", .podcastEpisode, minutes: 10)
    try f.log("5", .video, minutes: 500, creator: "Elsewhere")

    let breakdown = try #require(
      try f.journal.stats(period: .allTime, mediaType: .podcastEpisode).breakdown)

    #expect(breakdown.topCreators.map(\.name) == ["Acquired", "Huberman"])
    #expect(breakdown.topCreators.first?.minutes == 120)
    #expect(breakdown.topCreators.first?.entries == 2)
    #expect(breakdown.topCreators.map(\.share) == [120.0 / 220, 90.0 / 220])  // of podcast hours
  }

  @Test func fictionSplitInHours() throws {
    let f = try StatsFixture()
    try f.log("Novel", .book, minutes: 600, isFiction: true)
    try f.log("Essay", .book, minutes: 300, isFiction: false)
    try f.log("Who knows", .book, minutes: 100)

    let breakdown = try #require(try f.journal.stats(period: .allTime, mediaType: .book).breakdown)

    let fiction = try #require(breakdown.fiction)
    #expect(
      fiction.fictionMinutes == 600 && fiction.nonFictionMinutes == 300
        && fiction.unknownMinutes == 100)
    #expect(fiction.fictionShare == 0.6)
    #expect(fiction.nonFictionShare == 0.3)
    #expect(fiction.unknownShare == 0.1)
  }

  @Test func podcastGenres() throws {
    let f = try StatsFixture()
    try f.log("1", .podcastEpisode, minutes: 60, genre: "Business")
    try f.log("2", .podcastEpisode, minutes: 30, genre: "Science")
    try f.log("3", .podcastEpisode, minutes: 45, genre: "Business")
    try f.log("4", .podcastEpisode, minutes: 20)

    let breakdown = try #require(
      try f.journal.stats(period: .allTime, mediaType: .podcastEpisode).breakdown)

    #expect(breakdown.genres.map(\.name) == ["Business", "Science", nil])
    #expect(breakdown.genres.first?.minutes == 105)
    #expect(abs(breakdown.genres.map(\.share).reduce(0, +) - 1) < 1e-9)
  }

  @Test func reflectionAndRatingPerMedium() throws {
    let f = try StatsFixture()
    try f.log("a", .video, rating: 4, takeaway: "x")
    try f.log("b", .video, rating: 2)
    try f.log("c", .book, rating: 5, takeaway: "y")

    let breakdown = try #require(try f.journal.stats(period: .allTime, mediaType: .video).breakdown)

    #expect(breakdown.reflectionRate == 0.5)
    #expect(breakdown.averageRating == 3)
  }
}
