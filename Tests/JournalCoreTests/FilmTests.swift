import Foundation
import Testing

@testable import JournalCore

/// Films (documentaries included), logged by hand or from a search hit.
@MainActor
@Suite struct FilmTests {
  private func logDune(_ journal: Journal) throws -> LoggedItem {
    try journal.logItem(
      Candidate(
        title: "Dune: Part Two", creator: "Denis Villeneuve", mediaType: .film, year: 2024,
        coverURL: nil, sourceURL: nil, externalID: "itunes:1", durationMinutes: 166))
  }

  @Test func aFilmAsksTakeawaysTheConnectionAndAReview() throws {
    let journal = try makeJournal()
    let film = try logDune(journal)

    let fields = try journal.savedReflection(for: film.id).fields
    #expect(fields.map(\.kind) == [.takeaway, .takeaway, .connection, .review])
    #expect(fields.allSatisfy { $0.prompt == nil })
  }

  @Test func otherMediaKeepTheirPrompts() throws {
    let journal = try makeJournal()
    let book = try journal.logItem(title: "Sapiens", mediaType: .book)
    #expect(try journal.savedReflection(for: book.id).fields.allSatisfy { $0.prompt == nil })
  }

  @Test func aFilmsCreatorIsItsDirector() throws {
    let journal = try makeJournal()
    _ = try logDune(journal)

    let person = try #require(try journal.people().first)
    #expect(person.name == "Denis Villeneuve")
    #expect(person.kind == .director)
    #expect(try journal.people(kind: .director).count == 1)
  }

  @Test func filmsHaveTheirOwnHoursAndTopDirectors() throws {
    let journal = try makeJournal()
    _ = try logDune(journal)
    _ = try journal.logItem(title: "Sapiens", mediaType: .book)

    let stats = try journal.stats(period: .allTime)
    #expect(stats.minutesByMedia[.film] == 166)
    let detail = try #require(try journal.stats(period: .allTime, mediaType: .film).breakdown)
    #expect(detail.topCreators.map(\.name) == ["Denis Villeneuve"])
    #expect(detail.averageMinutes == 166)
  }

  @Test func aTypedEntryCanBecomeAFilmWithATypedLength() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Home movie")

    try journal.updateDetails(of: item.id, title: item.title, creator: nil, mediaType: .film)
    try journal.setDuration(of: item.id, minutes: 95)

    let film = try #require(try journal.items(mediaType: .film).first)
    #expect(film.durationMinutes == 95)
  }

  @Test func exportsNameFilms() throws {
    let journal = try makeJournal()
    _ = try logDune(journal)

    let note = try #require(try journal.exportVault().first { $0.path.hasPrefix("Items/") })
    #expect(note.path == "Items/Dune Part Two (film).md")
    #expect(note.contents.contains("type: film"))
    #expect(try journal.exportVault().contains { $0.path == "Templates/Film.md" })
    #expect(
      try journal.exportMarkdown().first?.contents.contains("*Film · Denis Villeneuve") == true)
  }

  @Test func aBackupKeepsFilms() throws {
    let journal = try makeJournal()
    _ = try logDune(journal)

    let restored = try makeJournal()
    try restored.restore(from: try journal.backupData())

    #expect(try restored.items().first?.mediaType == .film)
  }

  @Test func aMediaTypeThisVersionDoesNotKnowReadsAsUnsorted() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Hologram", mediaType: .book)
    let backup = try #require(String(data: try journal.backupData(), encoding: .utf8))
      .replacingOccurrences(of: "\"book\"", with: "\"hologram\"")

    let restored = try makeJournal()
    try restored.restore(from: Data(backup.utf8))

    let read = try #require(try restored.items().first)
    #expect(read.id == item.id)
    #expect(read.mediaType == nil)
  }
}
