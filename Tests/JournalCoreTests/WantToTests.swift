import Foundation
import Testing

@testable import JournalCore

/// "Want to": a built-in collection of what you plan to consume. It always exists, can't be
/// deleted, takes search results, and its slots light when what they hold is logged.
@MainActor
@Suite struct WantToTests {
  private let dune = Candidate(
    title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965,
    coverURL: URL(string: "https://covers.example/dune.jpg"), sourceURL: nil,
    externalID: "openlibrary:/works/OL893415W", pageCount: 412)
  private let heat = Candidate(
    title: "Heat", creator: "Michael Mann", mediaType: .film, year: 1995, coverURL: nil,
    sourceURL: URL(string: "https://example.com/heat"), externalID: "wikidata:Q470829",
    durationMinutes: 170)
  private let severance = Candidate(
    title: "Severance", creator: nil, mediaType: .series, year: 2022,
    coverURL: URL(string: "https://covers.example/severance.jpg"), sourceURL: nil,
    externalID: "tvmaze:44933", network: "Apple TV+")
  private let acquired = Candidate(
    title: "Acquired", creator: "Acquired", mediaType: .podcastEpisode, year: nil, coverURL: nil,
    sourceURL: nil, externalID: "itunes-show:1050462261", isPodcastShow: true, episodeCount: 250,
    feedURL: URL(string: "https://feeds.example/acquired.xml"), host: "Ben Gilbert")

  private func wantTo(_ journal: Journal) throws -> CollectionOverview {
    try #require(try journal.collection(try journal.ensureWantTo()))
  }

  @Test func alwaysExistsOnceEmptyAndWithoutACover() throws {
    let journal = try makeJournal()

    let first = try journal.ensureWantTo()
    let second = try journal.ensureWantTo()

    #expect(first == second)
    let all = try journal.collections()
    #expect(all.count == 1)
    let wall = try wantTo(journal)
    #expect(wall.isWantTo)
    #expect(wall.kind == .list)
    #expect(wall.slots.isEmpty)
    #expect(wall.coverURL == nil)
    #expect(!wall.canDelete)
  }

  @Test func otherCollectionsAreNotWantToAndCanBeDeleted() throws {
    let journal = try makeJournal()
    let id = try journal.addCollection(
      FoundCollection(kind: .author, title: "Frank Herbert", sourceID: "wikidata:Q7934", slots: []))

    let author = try #require(try journal.collection(id))

    #expect(!author.isWantTo)
    #expect(author.canDelete)
  }

  @Test func cannotBeDeleted() throws {
    let journal = try makeJournal()
    let id = try journal.ensureWantTo()

    #expect(throws: JournalError.cannotDeleteWantTo) { try journal.deleteCollection(id) }
    #expect(try journal.collection(id) != nil)
  }

  @Test func addingASearchResultAppendsAGreySlotOnce() throws {
    let journal = try makeJournal()

    try journal.addToWantTo(dune)
    try journal.addToWantTo(heat)
    try journal.addToWantTo(dune)

    let wall = try wantTo(journal)
    #expect(wall.slots.map(\.title) == ["Dune", "Heat"])
    #expect(wall.slots.allSatisfy { !$0.isLit })
    #expect(wall.slots[0].mediaType == .book)
    #expect(wall.slots[0].year == 1965)
    #expect(wall.slots[0].coverURL == URL(string: "https://covers.example/dune.jpg"))
    #expect(wall.slots[1].durationMinutes == 170)
    #expect(wall.slots[1].link == URL(string: "https://example.com/heat"))
    // Nothing on the cover: no number or place in a list.
    #expect(wall.slots.allSatisfy { $0.badge == nil })
  }

  @Test func addingCreatesWantToWhenMissing() throws {
    let journal = try makeJournal()

    try journal.addToWantTo(dune)

    #expect(try journal.collections().map(\.isWantTo) == [true])
  }

  @Test func aSlotLightsWhenWhatItHoldsIsLogged() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(dune)

    let entry = try journal.logItem(dune)

    let slot = try wantTo(journal).slots[0]
    #expect(slot.isLit)
    #expect(slot.entryID == entry.id)
  }

  @Test func aSameTitledWorkBySomeoneElseDoesNotLightIt() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(heat)

    _ = try journal.logItem(
      Candidate(
        title: "Heat", creator: "Bill Buford", mediaType: .film, year: 2006, coverURL: nil,
        sourceURL: nil, externalID: nil))

    #expect(!(try wantTo(journal).slots[0].isLit))
  }

  @Test func oneTapLogsAGreySlotWithItsCreator() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(dune)
    let slot = try wantTo(journal).slots[0]

    let entry = try journal.logSlot(slot.id)

    #expect(entry.title == "Dune")
    #expect(entry.creator == "Frank Herbert")
    #expect(entry.mediaType == .book)
    #expect(try wantTo(journal).slots[0].entryID == entry.id)
  }

  /// An episode added from the Library and deleted since: one tap logs it as the show's
  /// episode again, not as an episode of "Want to".
  @Test func aGreyEpisodeIsLoggedUnderItsOwnShow() throws {
    let journal = try makeJournal()
    let wantTo = try journal.ensureWantTo()
    let episode = try journal.logEpisode(
      TVEpisode(
        id: 1, place: EpisodePlace(season: 1, episode: 2),
        name: "Half Loop", runtimeMinutes: 55, url: nil),
      of: severance)
    try journal.toggle(.entry(episode.id), in: wantTo)
    try journal.deleteItem(episode.id)
    let slot = try self.wantTo(journal).slots[0]
    #expect(!slot.isLit)

    let entry = try journal.logSlot(slot.id)

    #expect(entry.creator == "Severance")
    #expect(entry.title == "Half Loop")
    let record = try journal.itemRecord(entry.id)
    #expect(record.externalID == SourceID.tvmazeEpisode.id(1))
    #expect(try self.wantTo(journal).slots[0].entryID == entry.id)
  }

  @Test func aShowIsOneSlotLitByAnyOfItsEpisodes() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(severance)
    try journal.addToWantTo(acquired)
    let grey = try wantTo(journal)
    #expect(grey.slots.map(\.title) == ["Severance", "Acquired"])
    #expect(grey.slots[0].show?.externalID == "tvmaze:44933")
    #expect(grey.slots[1].show?.isPodcastShow == true)
    #expect(grey.slots[1].show?.feedURL == URL(string: "https://feeds.example/acquired.xml"))

    let episode = try journal.logEpisode(
      TVEpisode(
        id: 1, place: EpisodePlace(season: 1, episode: 3), name: "In Perpetuity",
        runtimeMinutes: 50, url: nil),
      of: severance)

    let wall = try wantTo(journal)
    #expect(wall.slots[0].isLit)
    #expect(wall.slots[0].entryID == episode.id)
    #expect(!wall.slots[1].isLit)
  }

  @Test func aShowSlotIsNotLoggedInOneTap() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(severance)
    let slot = try wantTo(journal).slots[0]

    #expect(throws: JournalError.wholeShow) { try journal.logSlot(slot.id) }
  }

  @Test func aRemovedSlotComesBackWhenAddedAgain() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(dune)
    try journal.removeSlot(try wantTo(journal).slots[0].id)
    #expect(try wantTo(journal).slots.isEmpty)

    try journal.addToWantTo(dune)

    #expect(try wantTo(journal).slots.map(\.title) == ["Dune"])
  }

  @Test func isNeverRefreshed() async throws {
    let journal = try makeJournal()
    try journal.addToWantTo(dune)

    #expect(!journal.isDue(refreshedAt: nil, kind: .list))
  }

  @Test func isNotReviewedEvenWhenEverythingIsLogged() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(dune)
    _ = try journal.logItem(dune)

    let wall = try wantTo(journal)
    #expect(wall.isFinished)
    #expect(!wall.canReview)
  }

  /// Fresh: nothing collected yet, so the Collections tab says what to do first.
  @Test func collectionsAreFreshUntilSomethingIsCollected() throws {
    let journal = try makeJournal()
    #expect(try journal.collectionsAreFresh())

    _ = try journal.ensureWantTo()
    #expect(try journal.collectionsAreFresh())

    try journal.addToWantTo(dune)
    #expect(try !journal.collectionsAreFresh())
  }

  @Test func anyOtherCollectionMeansNotFresh() throws {
    let journal = try makeJournal()
    _ = try journal.ensureWantTo()
    _ = try journal.newCollection(named: "Desert island")

    #expect(try !journal.collectionsAreFresh())
  }
}
