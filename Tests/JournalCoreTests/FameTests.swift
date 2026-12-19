import Foundation
import Testing

@testable import JournalCore

/// How well known each hit is, as one 0–1 value whatever its source: Open Library's
/// readers and editions and a film's Wikipedias on a log scale, TVmaze's weight as it is, and the
/// source's own order where it has no number (Apple's podcasts and books, YouTube).
@Suite struct FameTests {
  private func hit(
    _ title: String, _ type: MediaType, id: String, popularity: Double? = nil, show: Bool = false
  ) -> Candidate {
    Candidate(
      title: title, creator: "Author \(id.split(separator: ":").last ?? "")", mediaType: type,
      year: nil, coverURL: nil,
      sourceURL: nil, externalID: id, isPodcastShow: show, popularity: popularity)
  }

  private func fame(of hits: [Candidate], medium: MediaType? = nil) async -> [String: Double] {
    let found = await Lookup(sources: [FixedSource(result: .success(hits))])
      // Every hit's creator is an "Author": all of them match the text.
      .search("author", medium: medium).candidates
    return Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0.fame ?? -1) })
  }

  @Test func aClassicIsFamousAndAStudyGuideIsNot() async {
    let fame = await fame(
      of: [
        hit("Crime and Punishment", .book, id: "openlibrary:1", popularity: 4984),
        hit("Crime and Punishment Notes", .book, id: "openlibrary:2", popularity: 24),
        hit("Crime and Punishment, a reader", .book, id: "openlibrary:3"),
      ], medium: .book)

    #expect(fame["openlibrary:1"]! >= 0.99)
    #expect((0.3...0.45).contains(fame["openlibrary:2"]!))
    #expect(fame["openlibrary:3"] == 0.1)
  }

  @Test func aFilmInManyWikipediasIsFamous() async {
    let fame = await fame(
      of: [
        hit("Inception", .film, id: "wikidata:1", popularity: 80),
        hit("Inception", .film, id: "wikidata:2", popularity: 1),
      ])

    #expect(fame["wikidata:1"]! >= 0.9)
    #expect(fame["wikidata:2"]! <= 0.2)
  }

  /// Apple Books gives its ratings count: Dostoevsky's main edition has about 1,800.
  @Test func appleBooksRatingsCountSaysIt() async {
    let fame = await fame(
      of: [
        hit("Crime and Punishment", .book, id: "applebooks:1", popularity: 1809),
        hit("Crime and Punishment", .book, id: "applebooks:2", popularity: 30),
        hit("Crime and Punishment", .book, id: "applebooks:3"),
      ], medium: .book)

    #expect(fame["applebooks:1"]! >= 0.95)
    #expect((0.4...0.5).contains(fame["applebooks:2"]!))
    #expect(fame["applebooks:3"] == 0.1)
  }

  /// Apple gives up to 3 shows, then episodes: each is rated by its place among its own kind.
  @Test func theFirstEpisodeIsRatedAmongEpisodes() async {
    let fame = await fame(
      of: [
        hit("Serial", .podcastEpisode, id: "itunes-show:1", show: true),
        hit("Serial Killers", .podcastEpisode, id: "itunes-show:2", show: true),
        hit("Serial: Episode 1", .podcastEpisode, id: "itunes:1"),
      ], medium: .podcastEpisode)

    #expect(fame["itunes:1"] == 0.5)
  }

  @Test func appleBooksRatingsAreReadFromItsAnswer() async throws {
    let json =
      #"{"results":[{"trackId":1,"trackName":"Crime and Punishment","artistName":"Fyodor Dostoyevsky","userRatingCount":1809}]}"#
    let books = try await AppleBooksSource(transport: FakeTransport(Data(json.utf8)))
      .search("crime and punishment")

    #expect(books.first?.popularity == 1809)
  }

  @Test func aBookFromBothSourcesKeepsTheHigherFame() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          Candidate(
            title: "Crime and Punishment", creator: "Fyodor Dostoevsky", mediaType: .book,
            year: nil, coverURL: nil, sourceURL: nil, externalID: "openlibrary:1",
            popularity: 4984)
        ])),
      FixedSource(
        result: .success([
          Candidate(
            title: "Crime and Punishment", creator: "Fyodor Dostoevsky", mediaType: .book,
            year: nil, coverURL: nil, sourceURL: nil, externalID: "applebooks:1", popularity: 30)
        ])),
    ])

    let books = await lookup.search("crime and punishment").candidates

    #expect(books.count == 1)
    #expect(books.first!.fame! >= 0.99)
  }

  @Test func aSeriesKeepsTVmazesWeight() async {
    let fame = await fame(of: [hit("Serial", .series, id: "tvmaze:1", popularity: 35)])

    #expect(fame["tvmaze:1"] == 0.35)
  }

  /// Apple ranks by its own measure of interest but gives no number: its order stands in.
  @Test func withoutANumberTheSourcesOrderSaysIt() async {
    let fame = await fame(
      of: [
        hit("Serial", .podcastEpisode, id: "itunes-show:1", show: true),
        hit("Serial Killers", .podcastEpisode, id: "itunes-show:2", show: true),
      ], medium: .podcastEpisode)

    #expect(fame["itunes-show:1"] == 0.5)
    #expect(fame["itunes-show:2"]! < 0.5)
  }
}
