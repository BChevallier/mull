import Foundation
import SwiftData
import Testing

@testable import JournalCore

/// Collections in the journal: stored with their slots, lit by
/// what's logged, wherever it was logged. Nothing about a slot's light is stored: it follows the
/// entries, so deleting a collection never touches them.
@MainActor
@Suite struct CollectionTests {
  private func book(_ title: String, by author: String, id: String? = nil) -> Candidate {
    Candidate(
      title: title, creator: author, mediaType: .book, year: nil, coverURL: nil, sourceURL: nil,
      externalID: id)
  }

  private let murakami = FoundCollection(
    kind: .author, title: "Haruki Murakami", sourceID: "wikidata:Q134798",
    slots: [
      CollectionSlot(
        id: "wikidata:Q1", title: "Norwegian Wood", otherTitles: ["ノルウェイの森"], mediaType: .book,
        year: 1987),
      CollectionSlot(id: "wikidata:Q2", title: "Kafka on the Shore", mediaType: .book, year: 2002),
      CollectionSlot(
        id: "wikidata:Q3", title: "1Q84", otherTitles: ["1Q84 (Roman)"], mediaType: .book,
        year: 2009),
    ])

  @Test func aCollectedCollectionIsListedWithItsSlotsInOrder() throws {
    let journal = try makeJournal()

    let id = try journal.addCollection(murakami)

    let collection = try #require(try journal.collections().first)
    #expect(collection.id == id)
    #expect(collection.title == "Haruki Murakami")
    #expect(collection.kind == .author)
    #expect(collection.slots.map(\.title) == ["Norwegian Wood", "Kafka on the Shore", "1Q84"])
    #expect(collection.litCount == 0)
  }

  @Test func whatWasLoggedBeforeLightsUpAndSoDoesWhatIsLoggedAfter() throws {
    let journal = try makeJournal()
    try journal.logItem(book("Norwegian Wood", by: "Haruki Murakami"))
    try journal.addCollection(murakami)

    #expect(try journal.collections().first?.slots.map(\.isLit) == [true, false, false])

    try journal.logItem(book("1Q84", by: "Haruki Murakami"))
    #expect(try journal.collections().first?.slots.map(\.isLit) == [true, false, true])
  }

  @Test func aTitleInAnotherLanguageLightsTheSameSlot() throws {
    let journal = try makeJournal()
    try journal.addCollection(murakami)

    try journal.logItem(book("ノルウェイの森", by: "村上春樹"))

    #expect(try journal.collections().first?.litCount == 1)
  }

  @Test func aBookDoesNotLightItsFilmAndAnotherAuthorsBookDoesNotLightIt() throws {
    let journal = try makeJournal()
    try journal.addCollection(murakami)

    try journal.logItem(
      Candidate(
        title: "Norwegian Wood", creator: "Tran Anh Hung", mediaType: .film, year: 2010,
        coverURL: nil, sourceURL: nil, externalID: nil))
    try journal.logItem(book("Norwegian Wood", by: "The Beatles Songbook Editors"))

    #expect(try journal.collections().first?.litCount == 0)
  }

  @Test func theSourcesIDLightsItsSlotWhateverTheTitle() throws {
    let journal = try makeJournal()
    let acquired = FoundCollection(
      kind: .podcast, title: "Acquired", sourceID: "itunes:1050462261",
      slots: [
        CollectionSlot(
          id: "podcast-episode:guid-tesla", title: "Tesla", mediaType: .podcastEpisode,
          year: 2024)
      ])
    try journal.addCollection(acquired)

    try journal.logItem(
      Candidate(
        title: "Tesla (Part 1)", creator: "Acquired", mediaType: .podcastEpisode, year: 2024,
        coverURL: nil, sourceURL: nil, externalID: "podcast-episode:guid-tesla"))

    #expect(try journal.collections().first?.litCount == 1)
  }

  @Test func deletingACollectionKeepsEveryEntry() throws {
    let journal = try makeJournal()
    try journal.logItem(book("Norwegian Wood", by: "Haruki Murakami"))
    let id = try journal.addCollection(murakami)

    try journal.deleteCollection(id)

    #expect(try journal.collections().isEmpty)
    #expect(try journal.context.fetch(FetchDescriptor<SlotRecord>()).isEmpty)
    #expect(try journal.items().map(\.title) == ["Norwegian Wood"])
  }

  @Test func collectingTheSameThingTwiceKeepsOneCollection() throws {
    let journal = try makeJournal()

    let first = try journal.addCollection(murakami)
    let second = try journal.addCollection(murakami)

    #expect(first == second)
    #expect(try journal.collections().count == 1)
  }

  /// Episodes are by their show exactly: "Acquired" isn't "Acquired Taste".
  @Test func anotherShowsEpisodeDoesNotLightIt() throws {
    let journal = try makeJournal()
    try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes:1",
        slots: [CollectionSlot(id: "ep:1", title: "Tesla", mediaType: .podcastEpisode)]))

    try journal.logItem(
      Candidate(
        title: "Tesla", creator: "Acquired Taste", mediaType: .podcastEpisode, year: nil,
        coverURL: nil, sourceURL: nil, externalID: "ep:other"))

    #expect(try journal.collections().first?.litCount == 0)
  }

  /// "Martin Luther King Jr.": the surname is King, not Jr.
  @Test func anAuthorsSurnameSkipsSuffixes() throws {
    let journal = try makeJournal()
    try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Martin Luther King Jr.", sourceID: "wikidata:Q8027",
        slots: [CollectionSlot(id: "wikidata:Q1", title: "Strength to Love", mediaType: .book)]))

    try journal.logItem(book("Strength to Love", by: "Sammy Davis Jr."))
    #expect(try journal.collections().first?.litCount == 0)
    try journal.logItem(book("Strength to Love", by: "Martin Luther King"))
    #expect(try journal.collections().first?.litCount == 1)
  }

  /// The same surname rule as search: a long surname spelt differently is still theirs, a short
  /// one must match, and a longer name that merely starts the same isn't.
  @Test func anAuthorsSurnameIsSpeltLooselyOnlyWhenLong() throws {
    let journal = try makeJournal()
    try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Fyodor Dostoevsky", sourceID: "wikidata:Q991",
        slots: [CollectionSlot(id: "wikidata:Q1", title: "The Idiot", mediaType: .book)]))
    try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Stephen King", sourceID: "wikidata:Q39829",
        slots: [CollectionSlot(id: "wikidata:Q2", title: "Carrie", mediaType: .book)]))

    try journal.logItem(book("The Idiot", by: "Fyodor Dostoyevsky"))
    try journal.logItem(book("Carrie", by: "Kingsley Amis"))

    let lit = try journal.collections().map { ($0.title, $0.litCount) }
    #expect(lit.first { $0.0 == "Fyodor Dostoevsky" }?.1 == 1)
    #expect(lit.first { $0.0 == "Stephen King" }?.1 == 0)
  }

  @Test func collectionsSurviveARelaunch() throws {
    let url = FileManager.default.temporaryDirectory
      .appending(path: "collections-\(UUID().uuidString)").appending(path: "Journal.store")
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Journal(location: .file(url)).addCollection(murakami)

    let reopened = try Journal(location: .file(url))

    #expect(try reopened.collections().first?.slots.count == 3)
  }
}
