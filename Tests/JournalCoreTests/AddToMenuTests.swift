import Foundation
import Testing

@testable import JournalCore

/// The "Add to…" menu, for a search result or a Library entry: which collections it lists, in
/// what order, which hold the title already (✓), and what choosing one does.
@MainActor
@Suite struct AddToMenuTests {
  private let dune = Candidate(
    title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: nil,
    sourceURL: nil, externalID: "openlibrary:/works/OL893415W")
  private let heat = Candidate(
    title: "Heat", creator: "Michael Mann", mediaType: .film, year: 1995, coverURL: nil,
    sourceURL: nil, externalID: "wikidata:Q470829")

  private func names(_ targets: [AddMenuItem]) -> [String] {
    targets.map { $0.isWantTo ? "Want to" : $0.title }
  }

  @Test func wantToFirstThenTheRestByName() throws {
    let journal = try makeJournal()
    try journal.newCollection(named: "zines")
    try journal.newCollection(named: "Desert island")
    try journal.newCollection(named: "Autumn")

    let targets = try journal.addTargets(for: .hit(dune))

    #expect(names(targets) == ["Want to", "Autumn", "Desert island", "zines"])
    #expect(targets.allSatisfy { !$0.holds })
  }

  @Test func theLastUsedComesFirst() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let autumn = try journal.newCollection(named: "Autumn")
    let island = try journal.newCollection(named: "Desert island")
    try journal.addSlot(heat, to: island)
    clock.advance(by: 60)
    try journal.addSlot(heat, to: autumn)

    #expect(try journal.lastUsedCollection() == autumn)
    #expect(
      names(try journal.addTargets(for: .hit(dune))) == ["Autumn", "Want to", "Desert island"])
  }

  @Test func wantToIsLastUsedUntilAnotherIsUsed() throws {
    let journal = try makeJournal()
    try journal.newCollection(named: "Autumn")

    #expect(try journal.lastUsedCollection() == (try journal.ensureWantTo()))
  }

  @Test func collectionsHoldingTheTitleAreTicked() throws {
    let journal = try makeJournal()
    let island = try journal.newCollection(named: "Desert island")
    try journal.addSlot(dune, to: island)

    let targets = try journal.addTargets(for: .hit(dune))

    #expect(targets.filter(\.holds).map(\.id) == [island])
  }

  @Test func choosingAnUntickedOneAddsAndATickedOneTakesItOut() throws {
    let journal = try makeJournal()
    let island = try journal.newCollection(named: "Desert island")

    let added = try journal.toggle(.hit(dune), in: island)
    #expect(added.outcome == .added)
    #expect(try journal.collection(island)?.slots.map(\.title) == ["Dune"])

    let removed = try journal.toggle(.hit(dune), in: island)
    #expect(removed.outcome == .removed)
    #expect(try journal.collection(island)?.slots.isEmpty == true)

    try journal.undo(removed)
    #expect(try journal.collection(island)?.slots.map(\.title) == ["Dune"])
  }

  @Test func takingOutDoesNotChangeTheLastUsed() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let autumn = try journal.newCollection(named: "Autumn")
    let island = try journal.newCollection(named: "Desert island")
    try journal.toggle(.hit(dune), in: island)
    clock.advance(by: 60)
    try journal.toggle(.hit(heat), in: autumn)
    clock.advance(by: 60)

    try journal.toggle(.hit(dune), in: island)

    #expect(try journal.lastUsedCollection() == autumn)
  }

  // Library entries.

  @Test func anEntryAddedMakesASlotLitAtOnce() throws {
    let journal = try makeJournal()
    let island = try journal.newCollection(named: "Desert island")
    let entry = try journal.logItem(dune)

    let added = try journal.toggle(.entry(entry.id), in: island)

    #expect(added.outcome == .added)
    let slots = try #require(try journal.collection(island)).slots
    #expect(slots.map(\.title) == ["Dune"])
    #expect(slots.map(\.entryID) == [entry.id])
    #expect(slots[0].mediaType == .book)
  }

  @Test func anEntryTypedByHandIsMatchedByItself() throws {
    let journal = try makeJournal()
    let island = try journal.newCollection(named: "Desert island")
    let typed = try journal.logItem(title: "Notes from the road", mediaType: .article)

    try journal.toggle(.entry(typed.id), in: island)

    #expect(try journal.collection(island)?.slots.map(\.entryID) == [typed.id])
  }

  @Test func anEpisodeKeepsItsPlaceOnTheCover() throws {
    let journal = try makeJournal()
    let island = try journal.newCollection(named: "Desert island")
    let show = Candidate(
      title: "Severance", creator: nil, mediaType: .series, year: 2022, coverURL: nil,
      sourceURL: nil, externalID: "tvmaze:44933")
    let episode = try journal.logEpisode(
      TVEpisode(
        id: nil, place: EpisodePlace(season: 1, episode: 3), name: "In Perpetuity",
        runtimeMinutes: 50, url: nil),
      of: show)

    try journal.toggle(.entry(episode.id), in: island)

    let slot = try #require(try journal.collection(island)?.slots.first)
    #expect(slot.entryID == episode.id)
    #expect(slot.badge == .episode(EpisodePlace(season: 1, episode: 3)))
  }

  @Test func collectionsAnEntryLightsAreTickedAndUntickingTakesItOut() throws {
    let journal = try makeJournal()
    let island = try journal.newCollection(named: "Desert island")
    try journal.addSlot(dune, to: island)
    let entry = try journal.logItem(dune)

    let targets = try journal.addTargets(for: .entry(entry.id))
    #expect(targets.filter(\.holds).map(\.id) == [island])

    let removed = try journal.toggle(.entry(entry.id), in: island)
    #expect(removed.outcome == .removed)
    #expect(try journal.collection(island)?.slots.isEmpty == true)
    #expect(try journal.items().map(\.title) == ["Dune"])
  }

  @Test func anEntryAddedAgainBringsItsSlotBack() throws {
    let journal = try makeJournal()
    let island = try journal.newCollection(named: "Desert island")
    let entry = try journal.logItem(dune)
    try journal.toggle(.entry(entry.id), in: island)
    try journal.toggle(.entry(entry.id), in: island)

    let back = try journal.toggle(.entry(entry.id), in: island)

    #expect(back.outcome == .restored)
    #expect(try journal.collection(island)?.slots.map(\.entryID) == [entry.id])
  }

  @Test func undoTakesBackAnEntryAdded() throws {
    let journal = try makeJournal()
    let island = try journal.newCollection(named: "Desert island")
    let entry = try journal.logItem(dune)

    try journal.undo(try journal.toggle(.entry(entry.id), in: island))

    #expect(try journal.collection(island)?.slots.isEmpty == true)
  }
}
