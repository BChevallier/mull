import Foundation
import Testing

@testable import JournalCore

/// A wall as a list: each collection remembers grid or list and how its list is sorted
/// (collection order, date logged, rating).
@MainActor
@Suite struct WallListTests {
  /// Three episodes: Tesla (180 min), Nvidia (90 min), Bonus (no length).
  private func acquired(_ journal: Journal) throws -> UUID {
    try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes:1",
        slots: [
          CollectionSlot(
            id: "guid:tesla", title: "Tesla", mediaType: .podcastEpisode, durationMinutes: 180),
          CollectionSlot(
            id: "guid:nvidia", title: "Nvidia", mediaType: .podcastEpisode, durationMinutes: 90),
          CollectionSlot(id: "guid:bonus", title: "bonus", mediaType: .podcastEpisode),
        ]))
  }

  private func wall(_ journal: Journal, _ id: UUID) throws -> CollectionOverview {
    try #require(try journal.collection(id))
  }

  private func rate(_ journal: Journal, _ entryID: UUID, _ rating: Int) throws {
    var reflection = try journal.savedReflection(for: entryID)
    reflection.rating = rating
    try journal.saveReflection(reflection, for: entryID)
  }

  @Test func aNewWallIsAGridInCollectionOrder() throws {
    let journal = try makeJournal()
    let wall = try wall(journal, try acquired(journal))

    #expect(wall.layout == .grid)
    #expect(wall.sort == .collection)
    #expect(wall.sortedSlots.map(\.title) == ["Tesla", "Nvidia", "bonus"])
  }

  @Test func eachCollectionRemembersItsViewAndSort() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let other = try journal.addCollection(
      FoundCollection(kind: .podcast, title: "Other", sourceID: "itunes:2", slots: []))

    try journal.setLayout(.list, of: id)
    try journal.setSort(.rating, of: id)

    #expect(try wall(journal, id).layout == .list)
    #expect(try wall(journal, id).sort == .rating)
    #expect(try wall(journal, other).layout == .grid)
    #expect(try wall(journal, other).sort == .collection)
  }

  /// A slot knows when its entry was logged; grey ones have no date.
  @Test func aLitSlotCarriesTheDateItWasLogged() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try acquired(journal)

    try journal.logSlot(try wall(journal, id).slots[1].id)

    #expect(try wall(journal, id).slots.map(\.loggedAt) == [nil, clock.now, nil])
  }

  /// Newest first; slots not logged yet follow, in collection order.
  @Test func byDateLoggedNewestFirst() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try acquired(journal)
    try journal.logSlot(try wall(journal, id).slots[2].id)
    clock.advance(by: 60)
    try journal.logSlot(try wall(journal, id).slots[1].id)

    try journal.setSort(.dateLogged, of: id)

    #expect(try wall(journal, id).sortedSlots.map(\.title) == ["Nvidia", "bonus", "Tesla"])
  }

  /// Highest first; unrated slots follow, in collection order.
  @Test func byRatingHighestFirst() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    let slots = try wall(journal, id).slots
    try rate(journal, try journal.logSlot(slots[0].id).id, 3)
    try rate(journal, try journal.logSlot(slots[2].id).id, 5)

    try journal.setSort(.rating, of: id)

    #expect(try wall(journal, id).sortedSlots.map(\.title) == ["bonus", "Tesla", "Nvidia"])
  }
}
