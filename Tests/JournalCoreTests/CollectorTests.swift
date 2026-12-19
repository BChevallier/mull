import Foundation
import Testing

@testable import JournalCore

/// Gathering a collection the add field offered: shown as collecting while its
/// sources answer, kept once built, said plainly when there's nothing clean or no connection.
@MainActor
@Suite struct CollectorTests {
  private let offer = CollectionOffer(kind: .author, title: "Haruki Murakami", sourceID: "Q134798")
  private let found = FoundCollection(
    kind: .author, title: "Haruki Murakami", sourceID: "wikidata:Q134798",
    slots: [CollectionSlot(id: "wikidata:Q1", title: "Norwegian Wood", mediaType: .book)])

  @Test func aCollectedOfferIsKeptAndNoLongerCollecting() async throws {
    let journal = try makeJournal()
    let collector = Collector(journal: journal) { _ in found }

    await collector.collect(offer)

    #expect(try journal.collections().map(\.title) == ["Haruki Murakami"])
    #expect(collector.collecting.isEmpty)
    #expect(collector.failure(of: offer) == nil)
  }

  @Test func nothingCleanToCollectIsSaidAsSuch() async throws {
    let journal = try makeJournal()
    let collector = Collector(journal: journal) { _ in nil }

    await collector.collect(offer)

    #expect(try journal.collections().isEmpty)
    #expect(collector.failure(of: offer) == .nothingToCollect)
  }

  @Test func noConnectionCanBeTriedAgain() async throws {
    let journal = try makeJournal()
    var fails = true
    let collector = Collector(journal: journal) { _ in
      if fails { throw URLError(.notConnectedToInternet) }
      return found
    }

    await collector.collect(offer)
    #expect(collector.failure(of: offer) == .unavailable)

    fails = false
    await collector.collect(offer)
    #expect(collector.failure(of: offer) == nil)
    #expect(try journal.collections().count == 1)
  }

  @Test func anOfferAlreadyCollectedIsntBuiltAgain() async throws {
    let journal = try makeJournal()
    try journal.addCollection(found)
    var built = 0
    let collector = Collector(journal: journal) { _ in
      built += 1
      return found
    }

    await collector.collect(offer)

    #expect(built == 0)
  }
}
