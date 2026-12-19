import Foundation
import Testing

@testable import JournalCore

@Suite struct FictionFromSubjectsTests {
  @Test(arguments: [
    (["Fiction", "Fantasy"], true as Bool?),
    (["Fiction, fantasy, general", "Magic"], true),
    (["Fantasy fiction"], true),
    (["Non-Fiction", "History"], false),
    (["nyt:paperback-nonfiction=2018-06-03"], false),
    (["Biography", "Physicists"], false),
    (Array(repeating: "Psychology", count: 12), false),  // many subjects, none fiction
    (["Chess"], nil),
    ([], nil),
  ])
  func readsTheFictionFlag(subjects: [String], expected: Bool?) {
    #expect(OpenLibrarySource.isFiction(subjects: subjects) == expected)
  }
}

@Suite struct LookupMetadataTests {
  @Test func openLibraryHitsCarryPagesAndFiction() async throws {
    let source = OpenLibrarySource(
      transport: FakeTransport(try fixture("openlibrary-mistborn-subjects")))

    let hit = try #require(try await source.search("Mistborn Sanderson").first)

    #expect(hit.title == "The Final Empire")
    #expect(hit.pageCount == 669)
    #expect(hit.isFiction == true)
  }

  @Test func podcastEpisodesCarryTheirGenre() async throws {
    let source = ITunesPodcastSource(
      transport: FakeTransport(try fixture("itunes-acquired-genre")))

    let hit = try #require(try await source.search("Acquired Tesla").first)

    #expect(hit.genre == "Technology")
  }
}

@MainActor
@Suite struct BookEnrichmentTests {
  private func source() throws -> OpenLibrarySource {
    OpenLibrarySource(transport: FakeTransport(try fixture("openlibrary-mistborn-subjects")))
  }

  @Test func fillsPagesFictionAndCoverOfBooksWithoutPages() async throws {
    let journal = try makeJournal()
    let book = try journal.logItem(
      Candidate(
        title: "The Final Empire", creator: "Brandon Sanderson", mediaType: .book, year: nil,
        coverURL: nil, sourceURL: nil, externalID: nil))

    await journal.enrichBooks(using: try source(), pause: .zero)

    let enriched = try #require(try journal.items().first { $0.id == book.id })
    #expect(enriched.pageCount == 669)
    #expect(enriched.isFiction == true)
    #expect(enriched.coverURL != nil)
    #expect(
      enriched.durationMinutes == ReadingTime.minutes(pages: 669, words: nil, wordsPerMinute: 238))
  }

  @Test func neverOverwritesWhatIsThereAndKeepsTypedLengths() async throws {
    let journal = try makeJournal()
    let cover = URL(string: "https://example.com/mine.jpg")!
    let book = try journal.logItem(
      Candidate(
        title: "The Final Empire", creator: "Brandon Sanderson", mediaType: .book, year: nil,
        coverURL: cover, sourceURL: nil, externalID: nil, isFiction: false))
    try journal.setDuration(of: book.id, minutes: 900)

    await journal.enrichBooks(using: try source(), pause: .zero)

    let enriched = try #require(try journal.items().first)
    #expect(enriched.coverURL == cover)
    #expect(enriched.isFiction == false)
    #expect(enriched.pageCount == 669)
    #expect(enriched.durationMinutes == 900)
  }

  @Test func noMatchChangesNothingAndEachBookIsAskedOnce() async throws {
    let journal = try makeJournal()
    _ = try journal.logItem(title: "A book nobody wrote", mediaType: .book)
    let transport = FakeTransport(try fixture("openlibrary-mistborn-subjects"))

    await journal.enrichBooks(using: OpenLibrarySource(transport: transport), pause: .zero)
    await journal.enrichBooks(using: OpenLibrarySource(transport: transport), pause: .zero)

    #expect(try journal.items().first?.pageCount == nil)
    #expect(transport.requested.count == 1)
  }

  @Test func aFailedLookupIsTriedAgainNextTime() async throws {
    let journal = try makeJournal()
    _ = try journal.logItem(
      Candidate(
        title: "The Final Empire", creator: "Brandon Sanderson", mediaType: .book, year: nil,
        coverURL: nil, sourceURL: nil, externalID: nil))

    await journal.enrichBooks(
      using: OpenLibrarySource(
        transport: FakeTransport(failing: URLError(.notConnectedToInternet))),
      pause: .zero)
    await journal.enrichBooks(using: try source(), pause: .zero)

    #expect(try journal.items().first?.pageCount == 669)
  }

  @Test func completeBooksAndOtherMediaAreSkipped() async throws {
    let journal = try makeJournal()
    _ = try journal.logItem(
      Candidate(
        title: "Has pages and a cover", creator: nil, mediaType: .book, year: nil,
        coverURL: URL(string: "https://example.com/c.jpg"),
        sourceURL: nil, externalID: "x", pageCount: 100))
    _ = try journal.logItem(title: "A video", mediaType: .video)
    let transport = FakeTransport(try fixture("openlibrary-mistborn-subjects"))

    await journal.enrichBooks(using: OpenLibrarySource(transport: transport), pause: .zero)

    #expect(transport.requested.isEmpty)
  }

  /// Re-reads the journal while it answers, as the app does when it comes to the front mid-lookup.
  struct RefreshingSource: MetadataSource {
    let journal: Journal
    let hits: [Candidate]
    var media: Set<MediaType> { [.book] }
    func search(_ text: String) async throws -> [Candidate] {
      await journal.refresh()
      return hits
    }
  }

  @Test func whatIsFoundIsSavedEvenIfTheJournalIsReReadMeanwhile() async throws {
    let journal = try makeJournal()
    _ = try journal.logItem(
      Candidate(
        title: "The Final Empire", creator: "Brandon Sanderson", mediaType: .book, year: nil,
        coverURL: nil, sourceURL: nil, externalID: nil))
    let pages = RefreshingSource(
      journal: journal,
      hits: [
        Candidate(
          title: "The Final Empire", creator: nil, mediaType: .book, year: nil, coverURL: nil,
          sourceURL: nil, externalID: nil, pageCount: 541)
      ])
    let cover = URL(string: "https://example.com/cover.jpg")!
    let covers = RefreshingSource(
      journal: journal,
      hits: [
        Candidate(
          title: "The Final Empire", creator: nil, mediaType: .book, year: nil, coverURL: cover,
          sourceURL: nil, externalID: nil)
      ])

    await journal.enrichBooks(using: pages, coverFallback: covers, pause: .zero)
    journal.refresh()

    let enriched = try #require(try journal.items().first)
    #expect(enriched.pageCount == 541)
    #expect(enriched.coverURL == cover)
  }

  @Test func aBookDeletedDuringTheLookupIsSkipped() async throws {
    let journal = try makeJournal()
    let book = try journal.logItem(
      Candidate(
        title: "The Final Empire", creator: "Brandon Sanderson", mediaType: .book, year: nil,
        coverURL: nil, sourceURL: nil, externalID: nil))
    struct DeletingSource: MetadataSource {
      let journal: Journal
      let id: UUID
      var media: Set<MediaType> { [.book] }
      func search(_ text: String) async throws -> [Candidate] {
        try await journal.deleteItem(id)
        await journal.refresh()
        return [
          Candidate(
            title: "The Final Empire", creator: nil, mediaType: .book, year: nil, coverURL: nil,
            sourceURL: nil, externalID: nil, pageCount: 541)
        ]
      }
    }

    await journal.enrichBooks(using: DeletingSource(journal: journal, id: book.id), pause: .zero)

    #expect(try journal.items().isEmpty)
  }

  @Test func fictionCanBeSetByHand() throws {
    let journal = try makeJournal()
    let book = try journal.logItem(title: "Novel", mediaType: .book)

    try journal.setFiction(of: book.id, to: true)

    #expect(try journal.items().first?.isFiction == true)
  }
}

@Suite struct BookSearchTextTests {
  @Test(arguments: [
    ("Book - Dune", "Dune"),
    ("Book- Die Welle", "Die Welle"),
    ("Mistborn (Mistborn 1)", "Mistborn"),
    ("Book - The Lies of Locke Lamora (Gentlemen Bastards 1)", "The Lies of Locke Lamora"),
    ("QualityLand 2.0", "QualityLand 2.0"),
    ("Booker's Prize", "Booker's Prize"),
  ])
  func cleansImportedTitles(title: String, expected: String) {
    #expect(Journal.searchText(forBookTitle: title) == expected)
  }
}

@Suite struct AppleBooksSourceTests {
  @Test func findsEbooksWithALargeCover() async throws {
    let source = AppleBooksSource(transport: FakeTransport(try fixture("applebooks-seed-money")))

    let hit = try #require(try await source.search("Seed Money").first)

    #expect(hit.title == "Seed Money")
    #expect(hit.creator == "Bartow J. Elmore")
    #expect(hit.mediaType == .book)
    #expect(hit.coverURL?.absoluteString.contains("600x600") == true)
  }
}

@MainActor
@Suite struct CoverFallbackTests {
  private func transport() throws -> RoutingTransport {
    RoutingTransport([
      ("openlibrary.org", try fixture("openlibrary-mistborn-subjects")),
      ("itunes.apple.com", try fixture("applebooks-seed-money")),
    ])
  }

  @Test func searchesWithTheCleanedTitle() async throws {
    let journal = try makeJournal()
    _ = try journal.logItem(title: "Book - The Final Empire (Mistborn 1)", mediaType: .book)
    let transport = try transport()

    await journal.enrichBooks(
      using: OpenLibrarySource(transport: transport),
      coverFallback: AppleBooksSource(transport: transport), pause: .zero)

    #expect(try journal.items().first?.pageCount == 669)
    let query = try #require(transport.requested.first?.absoluteString)
    #expect(!query.contains("Book") && !query.contains("Mistborn%201"))
  }

  @Test func appleBooksFillsTheCoverWhenOpenLibraryHasNone() async throws {
    let journal = try makeJournal()
    _ = try journal.logItem(
      Candidate(
        title: "Seed Money", creator: "Bartow Elemore", mediaType: .book, year: nil,
        coverURL: nil, sourceURL: nil, externalID: nil))
    let transport = try transport()

    await journal.enrichBooks(
      using: OpenLibrarySource(transport: transport),
      coverFallback: AppleBooksSource(transport: transport), pause: .zero)

    let book = try #require(try journal.items().first)
    #expect(book.coverURL?.host() == "is1-ssl.mzstatic.com")
    // Apple Books was searched by title alone (the imported author is misspelled).
    let apple = try #require(transport.requested.last?.absoluteString)
    #expect(apple.contains("itunes.apple.com") && !apple.contains("Elemore"))
  }

  @Test func eachBookIsStillAskedOnlyOnce() async throws {
    let journal = try makeJournal()
    _ = try journal.logItem(title: "Plant Science", mediaType: .book)
    let transport = try transport()
    let ol = OpenLibrarySource(transport: transport)
    let apple = AppleBooksSource(transport: transport)

    await journal.enrichBooks(using: ol, coverFallback: apple, pause: .zero)
    let afterFirst = transport.requested.count
    await journal.enrichBooks(using: ol, coverFallback: apple, pause: .zero)

    #expect(transport.requested.count == afterFirst)
  }
}
