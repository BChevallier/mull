import Foundation
import Testing

@testable import JournalCore

/// A finished collection's own review: a rating, takeaways and a few lines, offered once every
/// slot is logged and not before. A written review frames the cover in gold; when the
/// collection grows, the review stays but waits to be edited until it's finished again.
@MainActor
@Suite struct CollectionReviewTests {
  private func trilogy(in journal: Journal) throws -> UUID {
    try journal.addCollection(
      FoundCollection(
        kind: .filmSeries, title: "The Before Trilogy", sourceID: "wikidata:Q1",
        slots: ["Before Sunrise", "Before Sunset"].enumerated().map {
          CollectionSlot(id: "before:\($0)", title: $1, mediaType: .film)
        }))
  }

  private func logEverything(_ id: UUID, in journal: Journal) throws {
    for slot in try #require(try journal.collection(id)).slots { try journal.logSlot(slot.id) }
  }

  private let written = CollectionReview(
    rating: 5, takeaways: ["Time is the third character."], text: "Talk as plot.")

  /// A refresh adds a grey slot while the review is being written: what's typed keeps saving.
  @Test func aReviewBeingWrittenKeepsSavingWhenTheCollectionGrows() throws {
    let journal = try makeJournal()
    let id = try trilogy(in: journal)
    try logEverything(id, in: journal)
    let session = try journal.startReview(of: id)
    try journal.addSlot(
      Candidate(
        title: "Before Midnight", creator: nil, mediaType: .film, year: 2013, coverURL: nil,
        sourceURL: nil, externalID: "before:2"),
      to: id)

    try journal.saveReview(written, in: session)

    #expect(try journal.collection(id)?.review == written)
    #expect(throws: JournalError.collectionNotFinished) { try journal.startReview(of: id) }
  }

  @Test func aReviewIsOfferedOnlyOnceEverySlotIsLogged() throws {
    let journal = try makeJournal()
    let id = try trilogy(in: journal)
    let first = try #require(try journal.collection(id)?.slots.first)
    try journal.logSlot(first.id)
    #expect(try journal.collection(id)?.canReview == false)
    #expect(throws: JournalError.collectionNotFinished) {
      try journal.saveReview(written, of: id)
    }

    try logEverything(id, in: journal)
    #expect(try journal.collection(id)?.canReview == true)
  }

  @Test func aWrittenReviewIsKeptAndFramesTheCover() throws {
    let journal = try makeJournal()
    let id = try trilogy(in: journal)
    try logEverything(id, in: journal)
    #expect(try journal.collection(id)?.isReviewed == false)

    try journal.saveReview(written, of: id)
    let reviewed = try #require(try journal.collection(id))
    #expect(reviewed.review == written)
    #expect(reviewed.isReviewed)
  }

  /// Emptied again: no frame, as if never written.
  @Test func anEmptyReviewIsNoReview() throws {
    let journal = try makeJournal()
    let id = try trilogy(in: journal)
    try logEverything(id, in: journal)
    try journal.saveReview(written, of: id)
    try journal.saveReview(CollectionReview(rating: nil, takeaways: ["  "], text: " "), of: id)
    #expect(try journal.collection(id)?.isReviewed == false)
  }
}
