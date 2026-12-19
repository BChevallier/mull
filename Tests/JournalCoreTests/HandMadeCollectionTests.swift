import Foundation
import Testing

@testable import JournalCore

/// Hand-made collections: made with a name only, filled by hand like a playlist, any media mixed,
/// coloured by the medium most of their titles share.
@MainActor
@Suite struct HandMadeCollectionTests {
  private let dune = Candidate(
    title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: nil,
    sourceURL: nil, externalID: "openlibrary:/works/OL893415W")
  private let solaris = Candidate(
    title: "Solaris", creator: "Stanisław Lem", mediaType: .book, year: 1961, coverURL: nil,
    sourceURL: nil, externalID: "openlibrary:/works/OL2W")
  private let heat = Candidate(
    title: "Heat", creator: "Michael Mann", mediaType: .film, year: 1995, coverURL: nil,
    sourceURL: nil, externalID: "wikidata:Q470829")

  @Test func aNewCollectionHasOnlyItsNameAndNothingInIt() throws {
    let journal = try makeJournal()

    let id = try journal.newCollection(named: "  Desert island  ")

    let made = try #require(try journal.collection(id))
    #expect(made.title == "Desert island")
    #expect(made.kind == .list)
    #expect(made.isHandMade)
    #expect(!made.isWantTo)
    #expect(made.slots.isEmpty)
    #expect(made.coverURL == nil)
    #expect(made.canDelete)
  }

  @Test func aBlankNameIsRefused() throws {
    let journal = try makeJournal()

    #expect(throws: JournalError.emptyTitle) { try journal.newCollection(named: "  ") }
    #expect(try journal.collections().isEmpty)
  }

  @Test func twoCollectionsCanShareAName() throws {
    let journal = try makeJournal()

    let first = try journal.newCollection(named: "Favourites")
    let second = try journal.newCollection(named: "Favourites")

    #expect(first != second)
    #expect(try journal.collections().count == 2)
  }

  @Test func itIsRenamed() throws {
    let journal = try makeJournal()
    let id = try journal.newCollection(named: "Desert island")

    try journal.renameCollection(id, to: " Lighthouse ")

    #expect(try journal.collection(id)?.title == "Lighthouse")
    #expect(throws: JournalError.emptyTitle) { try journal.renameCollection(id, to: "") }
  }

  @Test func wantToIsNotRenamed() throws {
    let journal = try makeJournal()
    let id = try journal.ensureWantTo()

    #expect(throws: JournalError.cannotChangeWantTo) {
      try journal.renameCollection(id, to: "Later")
    }
  }

  @Test func deletingItKeepsTheEntries() throws {
    let journal = try makeJournal()
    let id = try journal.newCollection(named: "Desert island")
    try journal.addSlot(dune, to: id)
    _ = try journal.logItem(dune)

    try journal.deleteCollection(id)

    #expect(try journal.collection(id) == nil)
    #expect(try journal.items().map(\.title) == ["Dune"])
  }

  @Test func itTakesAnyMediumAndLightsLikeWantTo() throws {
    let journal = try makeJournal()
    let id = try journal.newCollection(named: "Desert island")

    try journal.addSlot(dune, to: id)
    try journal.addSlot(heat, to: id)
    _ = try journal.logItem(heat)

    let made = try #require(try journal.collection(id))
    #expect(made.slots.map(\.mediaType) == [.book, .film])
    #expect(made.slots.map(\.isLit) == [false, true])
  }

  @Test func itsMediumIsTheOneMostOfItsTitlesShare() throws {
    let journal = try makeJournal()
    let id = try journal.newCollection(named: "Desert island")
    #expect(try journal.collection(id)?.medium == nil)

    try journal.addSlot(dune, to: id)
    try journal.addSlot(heat, to: id)
    // One book, one film: tied.
    #expect(try journal.collection(id)?.medium == nil)

    try journal.addSlot(solaris, to: id)
    #expect(try journal.collection(id)?.medium == .book)
  }

  @Test func wantToHasAMediumToo() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(heat)

    #expect(try journal.collection(try journal.ensureWantTo())?.medium == .film)
  }

  @Test func aCollectionTheEngineBuiltHasItsKindsMedium() throws {
    let journal = try makeJournal()
    let id = try journal.addCollection(
      FoundCollection(kind: .author, title: "Frank Herbert", sourceID: "wikidata:Q7934", slots: []))

    let author = try #require(try journal.collection(id))
    #expect(author.medium == .book)
    #expect(!author.isHandMade)
  }

  @Test func itIsReviewedOnceFinished() throws {
    let journal = try makeJournal()
    let id = try journal.newCollection(named: "Desert island")
    try journal.addSlot(dune, to: id)
    #expect(try journal.collection(id)?.canReview == false)

    _ = try journal.logItem(dune)

    #expect(try journal.collection(id)?.canReview == true)
    let review = CollectionReview(rating: 4, takeaways: [], text: "Sand.")
    try journal.saveReview(review, of: id)
    #expect(try journal.collection(id)?.review == review)
  }

  @Test func itIsNeverRefreshed() throws {
    let journal = try makeJournal()
    let id = try journal.newCollection(named: "Desert island")
    try journal.addSlot(dune, to: id)

    #expect(!journal.isDue(refreshedAt: nil, kind: .list))
  }
}
