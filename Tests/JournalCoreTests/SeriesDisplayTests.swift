import Foundation
import Testing

@testable import JournalCore

/// What the views used to decide for themselves, now asked of the journal.
@MainActor
@Suite struct DisplayRulesTests {
  @Test func aSeriesDoesNotRepeatItsNameAsItsCreator() throws {
    let journal = try makeJournal()
    let series = try journal.logItem(title: "Severance", mediaType: .series)
    let book = try journal.logItem(
      Candidate(
        title: "Sapiens", creator: "Yuval Noah Harari", mediaType: .book, year: nil,
        coverURL: nil, sourceURL: nil, externalID: nil))

    #expect(series.byline == nil)
    #expect(book.byline == "Yuval Noah Harari")
  }

  @Test func aSeriesResultIsDescribedByItsNetwork() {
    let office = Candidate(
      title: "The Office", creator: "The Office", mediaType: .series, year: 2005, coverURL: nil,
      sourceURL: nil, externalID: nil, network: "NBC")
    let film = Candidate(
      title: "Dune", creator: "Denis Villeneuve", mediaType: .film, year: 2021, coverURL: nil,
      sourceURL: nil, externalID: nil)

    #expect(office.byline == "NBC")
    #expect(film.byline == "Denis Villeneuve")
  }

  @Test func returnPicksTheSeriesWhenItsNameIsTyped() {
    let series = Candidate(
      title: "Severance", creator: "Severance", mediaType: .series, year: 2022, coverURL: nil,
      sourceURL: nil, externalID: "tvmaze:44933")
    #expect(Lookup.defaultPick(query: "severance", candidates: [series]) == 0)
  }
}

/// Series entries typed by hand ask what an episode asks.
@MainActor
@Suite struct SeriesEntryRulesTests {
  @Test func anEpisodeTypedByHandAsksWhatAnEpisodeAsks() throws {
    let journal = try makeJournal()
    let typed = try journal.logItem(title: "The one with the cave", mediaType: .series)

    #expect(
      try journal.savedReflection(for: typed.id).fields.map(\.kind) == [
        .takeaway, .takeaway, .connection, .review,
      ])
  }
}
