import Foundation
import Testing

@testable import JournalCore

/// Removing a wrong slot: it leaves the wall and the count, and stays removed.
@MainActor
@Suite struct RemoveSlotTests {
  private func acquired(_ journal: Journal) throws -> UUID {
    try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:1",
        slots: [
          CollectionSlot(id: "a", title: "Tesla", mediaType: .podcastEpisode, durationMinutes: 60),
          CollectionSlot(id: "b", title: "Nvidia", mediaType: .podcastEpisode, durationMinutes: 60),
          CollectionSlot(id: "c", title: "Trailer", mediaType: .podcastEpisode, durationMinutes: 2),
        ]))
  }

  @Test func aRemovedSlotLeavesTheWallAndTheCount() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let wall = try #require(try journal.collection(id))
    try journal.logSlot(wall.slots[0].id)

    try journal.removeSlot(wall.slots[2].id)

    let after = try #require(try journal.collection(id))
    #expect(after.slots.map(\.title) == ["Tesla", "Nvidia"])
    #expect(after.progress.of == 2)
    #expect(after.progress.ofMinutes == 120)
    #expect(after.progress.fraction == 0.5)
  }

  /// Its entry, if logged, is never touched.
  @Test func removingALitSlotKeepsItsEntry() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let slot = try #require(try journal.collection(id)?.slots[0])
    let entry = try journal.logSlot(slot.id)

    try journal.removeSlot(slot.id)

    #expect(try journal.item(entry.id)?.title == "Tesla")
  }

  /// "Removed · Undo": the slot comes back where it was, logged or not.
  @Test func undoBringsItBackWhereItWas() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let wall = try #require(try journal.collection(id))
    try journal.logSlot(wall.slots[1].id)

    let removal = try journal.removeSlot(wall.slots[1].id)
    #expect(removal.outcome == .removed)
    #expect(removal.collection == "Acquired")
    try journal.undo(removal)

    let after = try #require(try journal.collection(id))
    #expect(after.slots.map(\.title) == ["Tesla", "Nvidia", "Trailer"])
    #expect(after.slots[1].isLit)
  }

  @Test func aTitleIsRemovedFromAHandMadeCollection() throws {
    let journal = try makeJournal()
    let id = try journal.newCollection(named: "Desert island")
    let dune = Candidate(
      title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: nil,
      sourceURL: nil, externalID: "openlibrary:/works/OL893415W")
    try journal.addSlot(dune, to: id)
    let slot = try #require(try journal.collection(id)?.slots.first)

    let removal = try journal.removeSlot(slot.id)

    #expect(try journal.collection(id)?.slots.isEmpty == true)
    try journal.undo(removal)
    #expect(try journal.collection(id)?.slots.map(\.title) == ["Dune"])
  }
}

/// Collections grow: the engine runs again in the background and adds new grey slots, refreshes
/// what the source says about the slots already there (covers, numbers, lengths), and never
/// brings a removed slot back. Offline, nothing changes and it's tried again later.
@MainActor
@Suite struct GrowingCollectionTests {
  private struct Episode {
    let title: String
    let day: Int
    var artwork: String? = nil
    var season: Int? = nil
    var number: Int? = nil
    var guid: String? = nil
    var minutes = 60
  }

  /// Acquired's feed, on recorded-style answers (Apple's show search, then its RSS feed).
  private func engine(
    _ episodes: [Episode]?, whileFetching: (@MainActor () -> Void)? = nil
  ) -> CollectionEngine {
    guard let episodes else {
      return CollectionEngine(transport: RoutingTransport([]), languages: ["en"])
    }
    let show =
      #"{"results":[{"wrapperType":"track","kind":"podcast","collectionId":1050462261,"collectionName":"Acquired","artworkUrl600":"https://art/acquired.jpg","feedUrl":"https://feeds.example/acquired.rss","trackCount":\#(episodes.count)}]}"#
    let items = episodes.map { episode in
      let art =
        (episode.artwork.map { #"<itunes:image href="\#($0)"/>"# } ?? "")
        + (episode.season.map { "<itunes:season>\($0)</itunes:season>" } ?? "")
        + (episode.number.map { "<itunes:episode>\($0)</itunes:episode>" } ?? "")
      return """
        <item><title>\(episode.title)</title><guid>\(episode.guid ?? "guid-\(episode.title)")</guid>\
        <pubDate>\(String(format: "%02d", episode.day)) Jan 2020 10:00:00 GMT</pubDate>\
        <itunes:duration>\(episode.minutes * 60)</itunes:duration>\(art)</item>
        """
    }
    let feed = """
      <?xml version="1.0"?><rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">\
      <channel><title>Acquired</title>\(items.joined())</channel></rss>
      """
    let routes = RoutingTransport([
      ("itunes.apple.com/search", Data(show.utf8)),
      ("feeds.example/acquired.rss", Data(feed.utf8)),
    ])
    return CollectionEngine(
      transport: whileFetching.map { InterruptedTransport(base: routes, during: $0) } ?? routes,
      languages: ["en"])
  }

  private let offer = CollectionOffer(
    kind: .podcast, title: "Acquired", sourceID: SourceID.itunesShow.id(1_050_462_261))

  private func collect(_ journal: Journal, _ episodes: [Episode]) async throws -> UUID {
    let found = try #require(try await engine(episodes).collect(offer))
    return try journal.addCollection(found)
  }

  private let day = 24 * 3600.0

  @Test func newEpisodesAppearAsGreySlots() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try await collect(journal, [Episode(title: "Tesla", day: 1)])
    try journal.logSlot(try #require(try journal.collection(id)?.slots.first).id)
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine([Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)]))

    let wall = try #require(try journal.collection(id))
    #expect(wall.slots.map(\.title) == ["Nvidia", "Tesla"])
    #expect(wall.slots.map(\.isLit) == [false, true])
  }

  /// A finished, reviewed collection that grows keeps its review; it can be edited again once
  /// the new slots are logged too.
  /// The app comes forward (the journal is re-read) while a refresh waits on the network: the
  /// new slots still land in the collection, instead of crashing on a stale record.
  @Test func aRefreshSurvivesTheJournalBeingReReadMidway() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try await collect(journal, [Episode(title: "Tesla", day: 1)])
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine(
        [Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)],
        whileFetching: { journal.refresh() }))

    #expect(try journal.collection(id)?.slots.map(\.title) == ["Nvidia", "Tesla"])
  }

  @Test func aReviewStaysWhenTheCollectionGrowsButWaitsToBeFinishedAgain() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try await collect(journal, [Episode(title: "Tesla", day: 1)])
    try journal.logSlot(try #require(try journal.collection(id)?.slots.first).id)
    let review = CollectionReview(rating: 4, takeaways: [], text: "Great on Tesla.")
    try journal.saveReview(review, of: id)
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine([Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)]))

    let grown = try #require(try journal.collection(id))
    #expect(grown.review == review)
    #expect(grown.isReviewed)
    #expect(!grown.canReview)
    #expect(throws: JournalError.collectionNotFinished) { try journal.saveReview(review, of: id) }
  }

  /// A recurring title ("Mailbag") at another length is a new episode: its own grey slot,
  /// while the one logged stays lit.
  @Test func aNewEpisodeWithAKeptTitleGetsItsOwnSlot() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let first = Episode(title: "Mailbag", day: 1, guid: "mailbag-1", minutes: 40)
    let id = try await collect(journal, [first])
    try journal.logSlot(try #require(try journal.collection(id)?.slots.first).id)
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine([first, Episode(title: "Mailbag", day: 8, guid: "mailbag-2", minutes: 55)]))

    let wall = try #require(try journal.collection(id))
    #expect(wall.slots.map(\.title) == ["Mailbag", "Mailbag"])
    #expect(wall.slots.map(\.durationMinutes) == [55, 40])
    #expect(wall.slots.map(\.isLit) == [false, true])
  }

  /// A slot removed by hand stays removed when a new episode shares its title; the new one
  /// comes in.
  @Test func aRemovedSlotStaysRemovedWhenANewEpisodeSharesItsTitle() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let trailer = Episode(title: "Trailer", day: 1, guid: "trailer-1", minutes: 2)
    let id = try await collect(journal, [trailer, Episode(title: "Tesla", day: 2)])
    let removed = try #require(try journal.collection(id)?.slots.first { $0.title == "Trailer" })
    try journal.removeSlot(removed.id)
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine([
        trailer, Episode(title: "Tesla", day: 2),
        Episode(title: "Trailer", day: 9, guid: "trailer-2", minutes: 5),
      ]))

    let wall = try #require(try journal.collection(id))
    #expect(wall.slots.map(\.title) == ["Trailer", "Tesla"])
    #expect(wall.slots.first?.durationMinutes == 5)
  }

  @Test func aRemovedSlotNeverComesBack() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let episodes = [Episode(title: "Tesla", day: 1), Episode(title: "Trailer", day: 2)]
    let id = try await collect(journal, episodes)
    let trailer = try #require(try journal.collection(id)?.slots.first { $0.title == "Trailer" })
    try journal.removeSlot(trailer.id)
    clock.advance(by: 2 * day)

    await journal.refreshCollections(using: engine(episodes))

    #expect(try journal.collection(id)?.slots.map(\.title) == ["Tesla"])
  }

  /// One added by hand isn't the source's: a refresh keeps it where it was.
  @Test func aSlotAddedByHandStays() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try await collect(journal, [Episode(title: "Tesla", day: 1)])
    try journal.addSlot(
      Candidate(
        title: "Lex Fridman on Nvidia", creator: "Lex Fridman Podcast",
        mediaType: .podcastEpisode, year: nil, coverURL: nil, sourceURL: nil,
        externalID: "podcast-episode:lex-1"),
      to: id)
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine([Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)]))

    #expect(
      try journal.collection(id)?.slots.map(\.title)
        == ["Nvidia", "Tesla", "Lex Fridman on Nvidia"])
  }

  /// Slots kept before slots had covers and numbers get them.
  @Test func slotsAlreadyThereGetTheirCoversAndNumbers() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: offer.sourceID,
        slots: [
          CollectionSlot(
            id: "podcast-episode:guid-Nvidia", title: "Nvidia", mediaType: .podcastEpisode),
          CollectionSlot(
            id: "podcast-episode:guid-Tesla", title: "Tesla", mediaType: .podcastEpisode),
        ]))
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine([
        Episode(title: "Tesla", day: 1, artwork: "https://art/tesla.jpg"),
        Episode(title: "Nvidia", day: 8),
      ]))

    let wall = try #require(try journal.collection(id))
    #expect(wall.slots.map(\.title) == ["Nvidia", "Tesla"])
    #expect(
      wall.slots.map(\.coverURL)
        == [URL(string: "https://art/acquired.jpg"), URL(string: "https://art/tesla.jpg")])
    #expect(wall.slots.map(\.badge) == [.number(2), .number(1)])
    #expect(wall.slots.map(\.durationMinutes) == [60, 60])
    #expect(wall.coverURL == URL(string: "https://art/acquired.jpg"))
  }

  /// A wall numbered by an older rule (counted) takes the feed's seasons and episodes.
  @Test func numbersFollowTheSourceNow() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: offer.sourceID,
        slots: [
          CollectionSlot(
            id: "podcast-episode:guid-Seinfeld", title: "Seinfeld", mediaType: .podcastEpisode,
            number: 212),
          CollectionSlot(
            id: "podcast-episode:guid-Pixar", title: "Pixar", mediaType: .podcastEpisode,
            number: 1),
        ]))
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine([
        Episode(title: "Pixar", day: 1, season: 1, number: 1),
        Episode(title: "Costco", day: 5, season: 13, number: 1),
        Episode(title: "Seinfeld", day: 9, season: 20, number: 3),
      ]))

    let wall = try #require(try journal.collection(id))
    #expect(wall.slots.map(\.title) == ["Seinfeld", "Costco", "Pixar"])
    #expect(
      wall.slots.map(\.badge) == [
        .episode(EpisodePlace(season: 20, episode: 3)),
        .episode(EpisodePlace(season: 13, episode: 1)),
        .episode(EpisodePlace(season: 1, episode: 1)),
      ])
  }

  /// A slot kept under another ID (an older way of naming episodes) is the same slot when its
  /// title is the same: not added twice.
  @Test func theSameTitleUnderAnotherIDIsTheSameSlot() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: offer.sourceID,
        slots: [CollectionSlot(id: "itunes:99", title: "Tesla", mediaType: .podcastEpisode)]))
    clock.advance(by: 2 * day)

    await journal.refreshCollections(using: engine([Episode(title: "Tesla", day: 1)]))

    let wall = try #require(try journal.collection(id))
    #expect(wall.slots.map(\.title) == ["Tesla"])
    #expect(wall.slots.first?.badge == .number(1))
  }

  /// What the source no longer lists stays where it was: it may be logged.
  @Test func aSlotTheSourceDropsStays() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try await collect(
      journal, [Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)])
    clock.advance(by: 2 * day)

    await journal.refreshCollections(using: engine([Episode(title: "Nvidia", day: 8)]))

    #expect(try journal.collection(id)?.slots.map(\.title) == ["Nvidia", "Tesla"])
  }

  /// Apple's search can answer with another show of a similar name: never merged in.
  @Test func anotherShowIsNeverMergedIn() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: SourceID.itunesShow.id(42),
        slots: [CollectionSlot(id: "x", title: "Tesla", mediaType: .podcastEpisode)]))
    clock.advance(by: 2 * day)

    await journal.refreshCollections(using: engine([Episode(title: "Nvidia", day: 8)]))

    #expect(try journal.collection(id)?.slots.map(\.title) == ["Tesla"])
  }

  /// A show kept by an older version under "itunes:" is still the same show.
  @Test func aShowKeptUnderAnOlderPrefixGrows() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes:1050462261",
        slots: [CollectionSlot(id: "x", title: "Tesla", mediaType: .podcastEpisode)]))
    clock.advance(by: 2 * day)

    await journal.refreshCollections(
      using: engine([Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)]))

    #expect(try journal.collection(id)?.slots.map(\.title) == ["Nvidia", "Tesla"])
  }

  @Test func offlineNothingChangesAndItIsTriedAgain() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try await collect(journal, [Episode(title: "Tesla", day: 1)])
    clock.advance(by: 2 * day)

    await journal.refreshCollections(using: engine(nil))
    #expect(try journal.collection(id)?.slots.map(\.title) == ["Tesla"])

    await journal.refreshCollections(
      using: engine([Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)]))
    #expect(try journal.collection(id)?.slots.map(\.title) == ["Nvidia", "Tesla"])
  }

  /// Refreshed before the collection rules last changed (how episodes are numbered): due again
  /// straight away, so walls take the new rules without waiting.
  @Test func aCollectionRefreshedUnderOlderRulesIsDueAgain() async throws {
    let clock = FakeClock(Journal.collectionRulesChanged.addingTimeInterval(-60))
    let journal = try makeJournal(clock: clock)
    let id = try await collect(journal, [Episode(title: "Tesla", day: 1)])
    clock.advance(by: 120)

    await journal.refreshCollections(
      using: engine([Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)]))

    #expect(try journal.collection(id)?.slots.count == 2)
  }

  /// Once refreshed, a show isn't asked again for a day.
  @Test func aFreshCollectionIsNotAskedAgainSoon() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try await collect(journal, [Episode(title: "Tesla", day: 1)])
    let newer = [Episode(title: "Tesla", day: 1), Episode(title: "Nvidia", day: 8)]

    await journal.refreshCollections(using: engine(newer))
    #expect(try journal.collection(id)?.slots.count == 1)

    clock.advance(by: 2 * day)
    await journal.refreshCollections(using: engine(newer))
    #expect(try journal.collection(id)?.slots.count == 2)
  }
}
