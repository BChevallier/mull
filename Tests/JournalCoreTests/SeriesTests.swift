import Foundation
import Testing

@testable import JournalCore

/// Series without a tracker: no counter, no steppers, no In progress by default. A series
/// entry is an episode; the whole show isn't an entry (it can be collected).
@MainActor
@Suite struct SeriesTests {
  @Test func aSeriesSearchHitIsNotLoggedAsAnEntry() throws {
    let journal = try makeJournal()
    let office = Candidate(
      title: "The Office", creator: "The Office", mediaType: .series, year: 2005,
      coverURL: nil, sourceURL: nil, externalID: "tvmaze:526", durationMinutes: 30)

    #expect(throws: JournalError.wholeShow) { try journal.logItem(office) }
    #expect(try journal.items().isEmpty)
  }

  @Test func aTypedSeriesIsNotInProgress() throws {
    let journal = try makeJournal()
    let series = try journal.logItem(title: "Severance", mediaType: .series)

    #expect(series.status == .finished)
    #expect(series.creator == "Severance")
    #expect(try journal.people().first?.kind == .creator)
  }

  @Test func turningAnEntryIntoASeriesChangesNothingElse() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Severance")

    try journal.updateDetails(of: item.id, title: "Severance", creator: nil, mediaType: .series)

    let series = try #require(try journal.items().first)
    #expect(series.status == .finished)
    #expect(series.creator == nil)
  }

}
