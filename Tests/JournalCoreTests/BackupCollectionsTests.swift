import Foundation
import Testing

@testable import JournalCore

/// A backup holds every collection (an engine one, "Want to", hand-made lists), with its slots in
/// order, removed ones included, and restoring brings them back lit by the restored entries.
@MainActor
@Suite struct BackupCollectionsTests {
  private let dune = Candidate(
    title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: nil,
    sourceURL: nil, externalID: "openlibrary:/works/OL893415W")

  /// A journal with an engine collection (one slot logged, one removed), "Want to" and a
  /// hand-made list.
  private func journalWithCollections() throws -> Journal {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let podcast = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:1",
        slots: ["Tesla", "Nvidia", "Trailer"].enumerated().map {
          CollectionSlot(
            id: "guid:\($0)", title: $1, mediaType: .podcastEpisode, number: $0 + 1,
            durationMinutes: 60)
        }, coverURL: URL(string: "https://art/acquired.jpg")))
    let slots = try #require(try journal.collection(podcast)).slots
    try journal.logSlot(slots[0].id)
    try journal.removeSlot(slots[2].id)
    clock.advance(by: 60)
    try journal.addSlot(dune, to: try journal.ensureWantTo())
    clock.advance(by: 60)
    let list = try journal.newCollection(named: "Desert island")
    try journal.addSlot(dune, to: list)
    try journal.setLayout(.list, of: list)
    try journal.markOpened(list)
    try journal.setQuestions(["Would I take it again?"], of: list)
    return journal
  }

  @Test func collectionsRoundTrip() throws {
    let original = try journalWithCollections()
    let copy = try makeJournal()

    try copy.restore(from: try original.backupData())

    #expect(try copy.collections() == original.collections())
    // Everything the backup holds, removed slots and dates included, came back as it was.
    #expect(try copy.backupData() == original.backupData())
    let acquired = try #require(try copy.collections().first { $0.title == "Acquired" })
    #expect(acquired.slots.map(\.title) == ["Tesla", "Nvidia"])
    #expect(acquired.slots.map(\.isLit) == [true, false])
  }

  @Test func restoringTwiceDuplicatesNothing() throws {
    let original = try journalWithCollections()
    let copy = try makeJournal()
    _ = try copy.ensureWantTo()
    let data = try original.backupData()

    try copy.restore(from: data)
    try copy.restore(from: data)

    #expect(
      try copy.collections().map(\.title).sorted() == ["Acquired", "Desert island", "Want to"])
    let wantTo = try #require(try copy.collections().first(where: \.isWantTo))
    #expect(wantTo.slots.map(\.title) == ["Dune"])
  }

  /// The journal already has the same author or podcast (collected again under a new id, or on
  /// another device): restoring updates it instead of adding a second wall.
  @Test func restoringIntoAJournalWithTheSameCollectionAddsNoSecond() throws {
    let original = try journalWithCollections()
    let copy = try makeJournal()
    try copy.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:1",
        slots: [CollectionSlot(id: "guid:0", title: "Tesla", mediaType: .podcastEpisode)]))

    try copy.restore(from: try original.backupData())

    #expect(try copy.collections().filter { $0.title == "Acquired" }.count == 1)
  }

  /// A backup written before collections were backed up still restores its entries.
  @Test func anOlderBackupStillRestores() throws {
    let journal = try makeJournal()

    let summary = try journal.restore(from: try fixture("backup-v2"))

    #expect(summary.added == 1)
    #expect(try journal.items().map(\.title) == ["Schachnovelle"])
    #expect(try journal.collections().isEmpty)
  }

  /// Reviews, chosen covers (entries and collections), voices' pictures (found and chosen) and
  /// the pictures of one's own behind them come back too: nothing in the journal is left out.
  @Test func reviewsCoversAndPicturesRoundTrip() throws {
    let original = try journalWithCollections()
    let list = try #require(try original.collections().first { $0.title == "Desert island" })
    try original.logSlot(try #require(list.slots.first).id)
    let review = CollectionReview(rating: 5, takeaways: ["Spice."], text: "Worth the sand.")
    try original.saveReview(review, of: list.id)
    let own = try original.saveCoverImage(try ChosenCoverTests.png())
    try original.setCover(own, ofCollection: list.id)
    let entry = try #require(try original.items().first { $0.title == "Dune" })
    try original.setCover(URL(string: "https://example.com/dune.jpg"), ofEntry: entry.id)
    try original.keepFoundPicture(
      URL(string: "https://example.com/herbert.jpg"), ofVoice: "Frank Herbert")
    try original.setPicture(own, ofVoice: "Frank Herbert")
    let copy = try makeJournal()

    try copy.restore(from: try original.backupData())

    #expect(try copy.backupData() == original.backupData())
    let restored = try #require(try copy.collections().first { $0.title == "Desert island" })
    #expect(restored.review == review)
    #expect(restored.coverURL == own)
    #expect(try copy.item(entry.id)?.coverURL == URL(string: "https://example.com/dune.jpg"))
    #expect(try copy.people().first { $0.name == "Frank Herbert" }?.pictureURL == own)
    #expect(try copy.voicesWithoutPicture() == original.voicesWithoutPicture())
    #expect(try !copy.voicesWithoutPicture().contains { $0.name == "Frank Herbert" })
    let file = try #require(copy.ownCoverFile(for: own))
    #expect(try Data(contentsOf: file) == ChosenCoverTests.png())
  }
}
