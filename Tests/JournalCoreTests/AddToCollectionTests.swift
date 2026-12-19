import Foundation
import Testing

@testable import JournalCore

/// Adding a search result by hand to any collection (one the engine built, or "Want to"), and
/// taking it back with Undo.
@MainActor
@Suite struct AddToCollectionTests {
  private let messiah = Candidate(
    title: "Dune Messiah", creator: "Frank Herbert", mediaType: .book, year: 1969,
    coverURL: URL(string: "https://covers.example/messiah.jpg"), sourceURL: nil,
    externalID: "apple-books:1")
  /// Written by others, but kept with Herbert's books by whoever collects them.
  private let atreides = Candidate(
    title: "House Atreides", creator: "Kevin J. Anderson", mediaType: .book, year: 1999,
    coverURL: nil, sourceURL: nil, externalID: "apple-books:2")

  private func herbert(_ journal: Journal) throws -> UUID {
    try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Frank Herbert", sourceID: "wikidata:Q7934",
        slots: [
          CollectionSlot(id: "wikidata:Q190192", title: "Dune", mediaType: .book, year: 1965),
          CollectionSlot(
            id: "wikidata:Q1170447", title: "Dune Messiah", mediaType: .book, year: 1969),
        ]))
  }

  private func titles(_ journal: Journal, _ id: UUID) throws -> [String] {
    try #require(try journal.collection(id)).slots.map(\.title)
  }

  @Test func aSearchResultGoesGreyAtTheEndOfAnyCollection() throws {
    let journal = try makeJournal()
    let id = try herbert(journal)

    let added = try journal.addSlot(atreides, to: id)

    #expect(added.outcome == .added)
    let wall = try #require(try journal.collection(id))
    #expect(wall.slots.map(\.title) == ["Dune", "Dune Messiah", "House Atreides"])
    #expect(!wall.slots[2].isLit)
    #expect(wall.slots[2].year == 1999)
    #expect(wall.progress.of == 3)
  }

  /// The engine's slot has another source's ID: the same title and medium is the same work.
  @Test func oneAlreadyThereIsNotAddedTwice() throws {
    let journal = try makeJournal()
    let id = try herbert(journal)

    let added = try journal.addSlot(messiah, to: id)

    #expect(added.outcome == .alreadyThere)
    #expect(try titles(journal, id) == ["Dune", "Dune Messiah"])
  }

  @Test func oneRemovedByHandComesBack() throws {
    let journal = try makeJournal()
    let id = try herbert(journal)
    try journal.removeSlot(try #require(try journal.collection(id)).slots[1].id)

    let added = try journal.addSlot(messiah, to: id)

    #expect(added.outcome == .restored)
    #expect(try titles(journal, id) == ["Dune", "Dune Messiah"])
  }

  /// Its own creator decides, not the collection's name: Anderson's book lights it.
  @Test func itLightsWithWhatItHoldsByItsOwnCreator() throws {
    let journal = try makeJournal()
    let id = try herbert(journal)
    try journal.addSlot(atreides, to: id)

    // Found elsewhere (another source's ID): matched by title, medium and creator.
    let entry = try journal.logItem(
      Candidate(
        title: "House Atreides", creator: "Kevin J. Anderson", mediaType: .book, year: 1999,
        coverURL: nil, sourceURL: nil, externalID: "openlibrary:/works/OL1W"))

    #expect(try #require(try journal.collection(id)).slots[2].entryID == entry.id)
  }

  @Test func oneTapLogsItWithItsOwnCreator() throws {
    let journal = try makeJournal()
    let id = try herbert(journal)
    try journal.addSlot(atreides, to: id)

    let entry = try journal.logSlot(try #require(try journal.collection(id)).slots[2].id)

    #expect(entry.creator == "Kevin J. Anderson")
  }

  @Test func undoTakesBackWhatTheAddDid() throws {
    let journal = try makeJournal()
    let id = try herbert(journal)
    try journal.removeSlot(try #require(try journal.collection(id)).slots[1].id)

    try journal.undo(try journal.addSlot(atreides, to: id))
    #expect(try titles(journal, id) == ["Dune"])

    try journal.undo(try journal.addSlot(messiah, to: id))
    #expect(try titles(journal, id) == ["Dune"])

    try journal.undo(
      try journal.addSlot(
        Candidate(
          title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: nil,
          sourceURL: nil, externalID: nil), to: id))
    #expect(try titles(journal, id) == ["Dune"])
  }

  @Test func wantToTakesItsAddsTheSameWay() throws {
    let journal = try makeJournal()

    let first = try journal.addToWantTo(atreides)
    let again = try journal.addToWantTo(atreides)

    #expect(first.outcome == .added)
    #expect(again.outcome == .alreadyThere)
    try journal.undo(first)
    #expect(try titles(journal, try journal.ensureWantTo()).isEmpty)
  }
}
