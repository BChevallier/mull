import Foundation
import Testing

@testable import JournalCore

/// Journals saved by an older version must open with today's model and keep everything.
/// `journal-2026-12-03.store` was written by the app as of commit f49dbb0, before v1's fields
/// (whole-show entries, the tracker marker, drafts) left the model: a rated and tagged book, a
/// podcast episode in progress with a session, a TV episode saved for later, Acquired collected
/// with Tesla lit, a voice note and a reading speed. When the stored model changes again, add a
/// fixture written by the version before the change and a test like this one.
@MainActor
@Suite struct StoreUpgradeTests {
  private func open() throws -> Journal { try openStoreFixture("journal-2026-12-03") }

  @Test func keepsEntriesReflectionsSessionsAndSettings() throws {
    let journal = try open()

    let items = try journal.items()
    #expect(Set(items.map(\.title)) == ["Schachnovelle", "Tesla", "The Dundies"])
    let book = try #require(items.first { $0.title == "Schachnovelle" })
    #expect(book.rating == 5)
    #expect(book.tags == ["chess"])
    #expect(book.pageCount == 96)
    #expect(
      try journal.savedReflection(for: book.id).fields[0].answer
        == "Isolation can sharpen and break a mind at once.")
    let tesla = try #require(items.first { $0.title == "Tesla" })
    #expect(tesla.isInProgress)
    #expect(try journal.sessions(of: tesla.id).map(\.label) == ["Part 1"])
    let dundies = try #require(items.first { $0.title == "The Dundies" })
    #expect(dundies.episode == EpisodePlace(season: 2, episode: 1))
    #expect(try journal.voiceNote(of: "Stefan Zweig").text == "Vienna, before.")
    #expect(try journal.readingSpeed() == 250)
  }

  @Test func collectionsAndTheirLightCarryOver() throws {
    let journal = try open()

    let acquired = try #require(try journal.collections().first)
    #expect(acquired.title == "Acquired")
    #expect(acquired.slots.map(\.isLit) == [true, false])
    // Kept before slots had covers and numbers: plain squares, no number, no gold frame yet.
    #expect(acquired.slots.allSatisfy { $0.coverURL == nil && $0.badge == nil })
    #expect(acquired.slots.allSatisfy { !$0.hasTakeaway })
  }
}

/// `journal-2026-12-03-before-list.store` was written by main as of d17d0b5, before walls
/// remembered grid or list and their sort: Acquired collected, Tesla lit and rated 4.
@MainActor
@Suite struct WallLayoutUpgradeTests {
  @Test func olderCollectionsOpenAsAGridInCollectionOrder() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-list")

    let acquired = try #require(try journal.collections().first)
    #expect(acquired.layout == .grid)
    #expect(acquired.sort == .collection)
    #expect(acquired.slots.map(\.title) == ["Tesla", "Nvidia"])
    #expect(acquired.slots.map(\.rating) == [4, nil])
    #expect(acquired.slots[0].loggedAt != nil)

    try journal.setLayout(.list, of: acquired.id)
    #expect(try journal.collection(acquired.id)?.layout == .list)
  }
}

/// `journal-2026-12-03-before-cover.store` was written as of aefd458, before collections kept
/// their own cover: Acquired (its first episode with artwork, Tesla lit) and Stefan Zweig (a
/// book with a cover).
@MainActor
@Suite struct CollectionCoverUpgradeTests {
  @Test func olderCollectionsShowTheirFirstSlotsCoverButAPersonNone() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-cover")

    let collections = try journal.collections()
    let acquired = try #require(collections.first { $0.title == "Acquired" })
    #expect(acquired.coverURL == URL(string: "https://covers.example/tesla.jpg"))
    #expect(acquired.slots.map(\.isLit) == [true, false])
    let zweig = try #require(collections.first { $0.title == "Stefan Zweig" })
    #expect(zweig.coverURL == nil)
  }
}

/// `journal-2026-12-03-before-growing.store` was written as of 907d532, before slots could be
/// removed and collections grew: Acquired with Nvidia and Tesla (lit), no covers.
@MainActor
@Suite struct GrowingCollectionUpgradeTests {
  @Test func olderSlotsAreAllShownAndTheCollectionIsRefreshedFirstThing() async throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-growing")

    let acquired = try #require(try journal.collections().first)
    #expect(acquired.slots.map(\.title) == ["Nvidia", "Tesla"])
    #expect(acquired.slots.map(\.isLit) == [false, true])

    // Never refreshed: due straight away. Offline here, so nothing changes.
    await journal.refreshCollections(
      using: CollectionEngine(transport: RoutingTransport([]), languages: ["en"]))
    #expect(try journal.collection(acquired.id)?.slots.count == 2)

    try journal.removeSlot(acquired.slots[0].id)
    #expect(try journal.collection(acquired.id)?.slots.map(\.title) == ["Tesla"])
  }
}

/// Opens a copy of a stored journal fixture, so the test never changes the fixture itself.
@MainActor
func openStoreFixture(_ name: String, clock: FakeClock? = nil) throws -> Journal {
  let source = try #require(
    Bundle(for: BundleToken.self).url(forResource: name, withExtension: "store"))
  let copy = FileManager.default.temporaryDirectory
    .appending(path: "upgrade-\(UUID().uuidString)").appending(path: "Journal.store")
  try FileManager.default.createDirectory(
    at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
  try FileManager.default.copyItem(at: source, to: copy)
  guard let clock else { return try Journal(location: .file(copy)) }
  return try Journal(location: .file(copy), now: { clock.now })
}

/// `journal-2026-12-03-before-opened.store` was written as of 3995f0c, before collections
/// remembered when they were last opened, on the test clock: Acquired (Tesla and Nvidia lit,
/// so finished), then Founders an hour later (nothing lit).
@MainActor
@Suite struct OverviewUpgradeTests {
  @Test func olderCollectionsCountAsOpenedWhenCollected() throws {
    // Written on the test clock: Acquired at its start, Founders an hour later.
    let clock = FakeClock()
    let journal = try openStoreFixture("journal-2026-12-03-before-opened", clock: clock)

    #expect(try journal.collections().map(\.title) == ["Founders", "Acquired"])
    #expect(try journal.collections(.finished).map(\.title) == ["Acquired"])
    #expect(try journal.collections(.unfinished).map(\.title) == ["Founders"])

    let acquired = try #require(try journal.collections().last)
    clock.advance(by: 2 * 3600)
    try journal.markOpened(acquired.id)
    #expect(try journal.collections().map(\.title) == ["Acquired", "Founders"])
  }
}

/// `journal-2026-12-03-before-chosen-cover.store` was written as of 70e8501, before covers
/// could be chosen: Acquired (its own cover, Nvidia and Tesla with theirs) and an entry for
/// Tesla with its own cover.
@MainActor
@Suite struct ChosenCoverUpgradeTests {
  @Test func olderCollectionsAndEntriesKeepTheirOwnCoversAndCanTakeAChosenOne() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-chosen-cover")
    let acquired = try #require(try journal.collections().first)
    let entry = try #require(try journal.items().first)
    let tesla = URL(string: "https://example.com/Tesla.jpg")!
    #expect(acquired.coverURL == URL(string: "https://example.com/acquired.jpg"))
    #expect(
      acquired.slots.map(\.coverURL) == [URL(string: "https://example.com/Nvidia.jpg"), tesla])
    #expect(entry.coverURL == URL(string: "https://example.com/tesla-entry.jpg"))

    try journal.setCover(tesla, ofCollection: acquired.id)
    let chosen = URL(string: "https://example.com/chosen.jpg")!
    try journal.setCover(chosen, ofEntry: entry.id)
    #expect(try journal.collection(acquired.id)?.coverURL == tesla)
    #expect(try journal.collection(acquired.id)?.slots.last?.coverURL == chosen)
  }
}

/// `journal-2026-12-03-before-voice-pictures.store` was written as of 5b5a0e5, before voices had
/// pictures: one book by Shannon Messenger, and a note about her.
@MainActor
@Suite struct VoicePictureUpgradeTests {
  @Test func olderVoicesKeepTheirNotesAndAreLookedUpOnce() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-voice-pictures")
    #expect(try journal.voiceNote(of: "Shannon Messenger").text == "Funny and warm.")
    #expect(try journal.people().first?.pictureURL == nil)
    #expect(try journal.voicesWithoutPicture().map(\.name) == ["Shannon Messenger"])

    let photo = URL(string: "https://example.com/messenger.jpg")!
    try journal.keepFoundPicture(photo, ofVoice: "Shannon Messenger")
    #expect(try journal.people().first?.pictureURL == photo)
    #expect(try journal.voiceNote(of: "Shannon Messenger").text == "Funny and warm.")
  }
}

/// `journal-2026-12-03-before-review.store` was written as of 55619f8, before collections could
/// be reviewed: The Before Trilogy, both films logged (finished).
@MainActor
@Suite struct CollectionReviewUpgradeTests {
  @Test func anOlderFinishedCollectionIsUnreviewedAndCanBeReviewed() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-review")
    let trilogy = try #require(try journal.collections().first)
    #expect(trilogy.isFinished)
    #expect(!trilogy.isReviewed)
    #expect(trilogy.canReview)

    let review = CollectionReview(rating: 5, takeaways: ["Talk as plot."], text: "")
    try journal.saveReview(review, of: trilogy.id)
    #expect(try journal.collection(trilogy.id)?.review == review)
  }
}

/// `journal-2026-12-03-before-want-to.store` was written as of 2da2bc3, before "Want to" and
/// slots added by hand: Frank Herbert's books (Dune logged, Dune Messiah grey).
@MainActor
@Suite struct WantToUpgradeTests {
  @Test func anOlderJournalGetsAnEmptyWantToAndKeepsItsCollections() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-want-to")

    let id = try journal.ensureWantTo()

    let all = try journal.collections()
    #expect(all.count == 2)
    #expect(all.filter(\.isWantTo).map(\.id) == [id])
    let herbert = try #require(all.first { !$0.isWantTo })
    #expect(herbert.slots.map(\.isLit) == [true, false])
    #expect(herbert.slots.allSatisfy { $0.show == nil })
    #expect(try journal.collection(id)?.slots.isEmpty == true)
  }

  @Test func anOlderGreySlotIsStillLoggedWithTheCollectionsName() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-want-to")
    let herbert = try #require(try journal.collections().first)

    let entry = try journal.logSlot(herbert.slots[1].id)

    #expect(entry.creator == "Frank Herbert")
  }
}

/// `journal-2026-12-03-before-last-added.store` was written as of 12b565a, before collections
/// remembered when a title was last added to them: Dune in "Want to", logged.
@MainActor
@Suite struct LastAddedUpgradeTests {
  @Test func wantToIsTheLastUsedAndStillHoldsItsTitle() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-last-added")
    let wantTo = try journal.ensureWantTo()

    #expect(try journal.lastUsedCollection() == wantTo)
    #expect(try journal.collection(wantTo)?.slots.map(\.isLit) == [true])
    let dune = try #require(try journal.items().first)
    #expect(try journal.addTargets(for: .entry(dune.id)).map(\.holds) == [true])
  }

  @Test func aNewCollectionUsedBecomesTheLastUsed() throws {
    let journal = try openStoreFixture("journal-2026-12-03-before-last-added")
    let island = try journal.newCollection(named: "Desert island")
    let dune = try #require(try journal.items().first)

    try journal.toggle(.entry(dune.id), in: island)

    #expect(try journal.lastUsedCollection() == island)
  }
}
