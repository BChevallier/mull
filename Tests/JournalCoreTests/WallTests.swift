import Foundation
import Testing

@testable import JournalCore

/// A collection's wall: its slots in order, how far along it is (items, and hours
/// where lengths are known), one tap to log a grey slot, Saved for later on slots. Replaces v1's
/// show page: a show's episodes and hours now live on its wall.
@MainActor
@Suite struct WallTests {
  private func acquired(_ journal: Journal) throws -> UUID {
    try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes:1",
        slots: [
          CollectionSlot(
            id: "guid:tesla", title: "Tesla", mediaType: .podcastEpisode, year: 2018,
            durationMinutes: 180, url: URL(string: "https://acquired.fm/tesla")),
          CollectionSlot(
            id: "guid:nvidia", title: "Nvidia", mediaType: .podcastEpisode, durationMinutes: 90),
          CollectionSlot(id: "guid:bonus", title: "Bonus", mediaType: .podcastEpisode),
        ]))
  }

  private func wall(_ journal: Journal, _ id: UUID) throws -> CollectionOverview {
    try #require(try journal.collection(id))
  }

  @Test func aNewWallIsAllGreyWithNothingDone() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)

    let wall = try wall(journal, id)

    // A grey slot's panel links to its page.
    #expect(wall.slots[0].link == URL(string: "https://acquired.fm/tesla"))

    #expect(wall.slots.map(\.title) == ["Tesla", "Nvidia", "Bonus"])
    #expect(wall.slots.allSatisfy { !$0.isLit })
    #expect(
      wall.progress
        == CollectionOverview.Progress(lit: 0, of: 3, litMinutes: 0, ofMinutes: 270, untimed: 1))
  }

  @Test func oneTapLogsAGreySlotAsAnEpisodeOfTheShow() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let tesla = try wall(journal, id).slots[0]

    let entry = try journal.logSlot(tesla.id)

    #expect(entry.title == "Tesla")
    #expect(entry.creator == "Acquired")
    #expect(entry.mediaType == .podcastEpisode)
    #expect(entry.durationMinutes == 180)
    #expect(entry.link == URL(string: "https://acquired.fm/tesla"))
    let lit = try wall(journal, id)
    #expect(lit.slots.map(\.isLit) == [true, false, false])
    #expect(lit.slots[0].entryID == entry.id)
    #expect(
      lit.progress
        == CollectionOverview.Progress(lit: 1, of: 3, litMinutes: 180, ofMinutes: 270, untimed: 1))
  }

  /// "Finished" is offered on grey slots; a lit one keeps its one entry.
  @Test func aLitSlotIsNotLoggedTwice() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let tesla = try wall(journal, id).slots[0]

    let first = try journal.logSlot(tesla.id)
    let again = try journal.logSlot(tesla.id)

    #expect(again.id == first.id)
    #expect(try journal.items().count == 1)
  }

  @Test func aSeriesSlotIsLoggedAsThatEpisode() throws {
    let journal = try makeJournal()
    let id = try journal.addCollection(
      FoundCollection(
        kind: .series, title: "Breaking Bad", sourceID: "tvmaze:169",
        slots: [
          CollectionSlot(
            id: "tvmaze-episode:12", title: "Seven Thirty-Seven", mediaType: .series,
            place: 2001, durationMinutes: 47)
        ]))

    let entry = try journal.logSlot(try wall(journal, id).slots[0].id)

    #expect(entry.title == "Seven Thirty-Seven")
    #expect(entry.creator == "Breaking Bad")
    #expect(entry.episode == EpisodePlace(season: 2, episode: 1))
    #expect(try wall(journal, id).slots[0].isLit)
  }

  /// A book series has no one author: the book is logged with none.
  @Test func anAuthorsBookIsLoggedAsTheirs() throws {
    let journal = try makeJournal()
    let zweig = try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Stefan Zweig", sourceID: "wikidata:Q78491",
        slots: [CollectionSlot(id: "wikidata:Q1", title: "Schachnovelle", mediaType: .book)]))
    let potter = try journal.addCollection(
      FoundCollection(
        kind: .bookSeries, title: "Harry Potter", sourceID: "wikidata:Q8337",
        slots: [
          CollectionSlot(
            id: "wikidata:Q2", title: "Harry Potter and the Goblet of Fire", mediaType: .book)
        ]))

    #expect(try journal.logSlot(try wall(journal, zweig).slots[0].id).creator == "Stefan Zweig")
    #expect(try journal.logSlot(try wall(journal, potter).slots[0].id).creator == nil)
  }

  /// Logging anywhere (the add field, another wall) lights every slot that matches.
  @Test func loggingAnywhereLightsEveryMatchingSlot() throws {
    let journal = try makeJournal()
    let book = CollectionSlot(id: "wikidata:Q1", title: "Schachnovelle", mediaType: .book)
    let zweig = try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Stefan Zweig", sourceID: "wikidata:Q78491", slots: [book]))
    let novellas = try journal.addCollection(
      FoundCollection(kind: .bookSeries, title: "Novellas", sourceID: "wikidata:Q9", slots: [book]))

    try journal.logSlot(try wall(journal, zweig).slots[0].id)

    #expect(try wall(journal, novellas).slots[0].isLit)
  }

  @Test func aSlotSavedForLaterShowsSoForSevenDays() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try acquired(journal)
    let entry = try journal.logSlot(try wall(journal, id).slots[0].id)

    try journal.saveForLater(entry.id)
    #expect(try wall(journal, id).slots[0].isSavedForLater)

    clock.advance(by: 8 * 86_400)
    #expect(try !wall(journal, id).slots[0].isSavedForLater)
    #expect(try wall(journal, id).slots[0].isLit)
  }

  /// The bar follows hours when every slot has a length, else items: one short episode of 300
  /// mostly unknown ones doesn't fill it.
  @Test func theBarFollowsHoursOnlyWhenEveryLengthIsKnown() {
    typealias Progress = CollectionOverview.Progress
    #expect(
      Progress(lit: 1, of: 2, litMinutes: 180, ofMinutes: 270, untimed: 0).fraction == 2.0 / 3)
    #expect(
      Progress(lit: 1, of: 300, litMinutes: 1, ofMinutes: 1, untimed: 299).fraction == 1.0 / 300)
    #expect(Progress(lit: 1, of: 4, litMinutes: 0, ofMinutes: 0, untimed: 4).fraction == 0.25)
    #expect(Progress(lit: 0, of: 0, litMinutes: 0, ofMinutes: 0, untimed: 0).fraction == 0)
  }

  /// An older entry saved for later still marks the slot, though a newer one lights it.
  @Test func anyMatchingEntrySavedForLaterMarksTheSlot() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try acquired(journal)
    let older = try journal.logSlot(try wall(journal, id).slots[0].id)
    try journal.saveForLater(older.id)
    clock.advance(by: 60)
    try journal.logItem(
      Candidate(
        title: "Tesla", creator: "Acquired", mediaType: .podcastEpisode, year: 2018,
        coverURL: nil, sourceURL: nil, externalID: nil))

    #expect(try wall(journal, id).slots[0].isSavedForLater)
  }

  /// A TV episode without its place is still an episode of the show, never a whole-show entry.
  @Test func aSeriesSlotWithoutAPlaceIsStillAnEpisode() throws {
    let journal = try makeJournal()
    let id = try journal.addCollection(
      FoundCollection(
        kind: .series, title: "Breaking Bad", sourceID: "tvmaze:169",
        slots: [CollectionSlot(id: "tvmaze-episode:99", title: "Special", mediaType: .series)]))

    let entry = try journal.logSlot(try wall(journal, id).slots[0].id)

    #expect(entry.title == "Special")
    #expect(entry.creator == "Breaking Bad")
    #expect(try wall(journal, id).slots[0].entryID == entry.id)
  }

  @Test func laterOnALitSlotSavesItAndAgainTakesItBack() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let entry = try journal.logSlot(try wall(journal, id).slots[0].id)

    try journal.toggleSavedForLater(entry.id)
    #expect(try wall(journal, id).slots[0].isSavedForLater)

    try journal.toggleSavedForLater(entry.id)
    #expect(try !wall(journal, id).slots[0].isSavedForLater)
  }

  /// Matching is by source ID first, then by title: a newer entry that only shares the title
  /// doesn't take the slot from the one logged from it.
  @Test func theEntryLoggedFromTheSlotKeepsItOverANewerNamesake() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try acquired(journal)
    let logged = try journal.logSlot(try wall(journal, id).slots[0].id)
    clock.advance(by: 60)
    try journal.logItem(
      Candidate(
        title: "Tesla", creator: "Acquired", mediaType: .podcastEpisode, year: 2018,
        coverURL: nil, sourceURL: nil, externalID: nil))

    #expect(try wall(journal, id).slots[0].entryID == logged.id)
  }

  /// A slot shows its cover; the gold frame comes once its entry has a written takeaway.
  @Test func aSlotShowsItsCoverAndAGoldFrameOnceATakeawayIsWritten() throws {
    let journal = try makeJournal()
    let cover = URL(string: "https://example.com/tesla.jpg")!
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:1",
        slots: [
          CollectionSlot(
            id: "guid:tesla", title: "Tesla", mediaType: .podcastEpisode, number: 212,
            coverURL: cover)
        ]))
    let slot = try wall(journal, id).slots[0]
    #expect(slot.coverURL == cover)
    #expect(!slot.hasTakeaway)

    let entry = try journal.logSlot(slot.id)
    #expect(entry.coverURL == cover)  // the entry keeps the slot's cover
    #expect(try !wall(journal, id).slots[0].hasTakeaway)
    var reflection = try journal.savedReflection(for: entry.id)
    reflection.fields[0].answer = "Reinvest in the core."
    try journal.saveReflection(reflection, for: entry.id)

    #expect(try wall(journal, id).slots[0].hasTakeaway)
  }

  /// Podcast slots carry their episode number, TV slots their season and episode.
  @Test func podcastAndTVSlotsCarryTheirNumber() throws {
    let journal = try makeJournal()
    let podcast = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:1",
        slots: [
          CollectionSlot(id: "guid:t", title: "Tesla", mediaType: .podcastEpisode, number: 212),
          CollectionSlot(id: "guid:q", title: "Q&A", mediaType: .podcastEpisode),
        ]))
    let series = try journal.addCollection(
      FoundCollection(
        kind: .series, title: "Breaking Bad", sourceID: "tvmaze:169",
        slots: [
          CollectionSlot(
            id: "tvmaze-episode:12", title: "Mandala", mediaType: .series, place: 2006)
        ]))

    #expect(try wall(journal, podcast).slots.map(\.badge) == [.number(212), nil])
    #expect(
      try wall(journal, series).slots.map(\.badge)
        == [.episode(EpisodePlace(season: 2, episode: 6))])
  }

  /// A card shows its entry's stars once rated.
  @Test func aSlotCarriesItsEntrysRating() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let entry = try journal.logSlot(try wall(journal, id).slots[0].id)
    #expect(try wall(journal, id).slots[0].rating == nil)

    var reflection = try journal.savedReflection(for: entry.id)
    reflection.rating = 4
    try journal.saveReflection(reflection, for: entry.id)

    #expect(try wall(journal, id).slots.map(\.rating) == [4, nil, nil])
  }

  @Test func aDeletedCollectionHasNoWall() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)

    try journal.deleteCollection(id)

    #expect(try journal.collection(id) == nil)
  }
}
