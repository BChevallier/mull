import Foundation
import Testing

@testable import JournalCore

/// Among equally close hits, the better-known one comes first, across media too
/// (by `Fame`).
@Suite struct PopularityTests {
  private func hit(
    _ title: String, _ type: MediaType, _ id: String, popularity: Double? = nil
  ) -> Candidate {
    Candidate(
      title: title, creator: nil, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "\(type == .film ? "wikidata" : "openlibrary"):\(id)", popularity: popularity)
  }

  @Test func theBetterKnownBookComesFirstAmongEquallyCloseOnes() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("Crime and Punishment", .book, "guide", popularity: 16),
          hit("Crime and Punishment", .book, "novel", popularity: 3806),
        ]))
    ])

    let ids = await lookup.search("crime and punishment").candidates.map(\.id)

    #expect(ids == ["openlibrary:novel", "openlibrary:guide"])
  }

  @Test func aCloserTitleStillBeatsAMorePopularOne() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("Crime and Punishment in History", .book, "popular", popularity: 9000),
          // No count at all: the least known. An exact title still wins.
          hit("Crime and Punishment", .book, "exact"),
        ]))
    ])

    let ids = await lookup.search("crime and punishment").candidates.map(\.id)

    #expect(ids.first == "openlibrary:exact")
  }

  @Test func theBestKnownLeadsWhateverItsMedium() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("Dune", .book, "b1", popularity: 1), hit("Dune", .book, "b2", popularity: 50),
        ])),
      FixedSource(
        result: .success([
          hit("Dune", .film, "f1", popularity: 2), hit("Dune", .film, "f2", popularity: 133),
        ])),
    ])

    let ids = await lookup.search("dune").candidates.map(\.id)

    // Villeneuve's film (133 Wikipedias) is better known than any of these books.
    #expect(ids == ["wikidata:f2", "openlibrary:b2", "wikidata:f1", "openlibrary:b1"])
  }

  @Test func aHitWithoutPopularityCountsAsLeastKnown() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("Sapiens", .book, "unknown"), hit("Sapiens", .book, "known", popularity: 10),
        ]))
    ])

    let ids = await lookup.search("sapiens").candidates.map(\.id)

    #expect(ids == ["openlibrary:known", "openlibrary:unknown"])
  }

  @Test func openLibraryHitsCarryHowManyReadersAndEditionsTheyHave() async throws {
    let json = #"""
      {"docs":[{"key":"/works/OL1W","title":"Crime and Punishment","author_name":["Fyodor Dostoevsky"],
      "edition_count":1178,"readinglog_count":3806},
      {"key":"/works/OL2W","title":"Crime and Punishment Notes","author_name":["James Roberts"],
      "edition_count":8,"readinglog_count":16},
      {"key":"/works/OL3W","title":"Crime and Punishment, a reader"}]}
      """#
    let source = OpenLibrarySource(transport: FakeTransport(Data(json.utf8)))

    let hits = try await source.search("crime and punishment")

    let expected: [Double?] = [4984, 24, nil]  // readers + editions
    #expect(hits.map(\.popularity) == expected)
  }
}
