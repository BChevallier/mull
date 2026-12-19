import Foundation
import Testing

@testable import JournalCore

/// A collection's own cover, by kind, on recorded answers: a podcast's artwork, a TV show's
/// poster, a writer's or director's photo from Commons (only free images are there), a series'
/// first book or film.
@Suite struct CollectionCoverTests {
  private func podcastEngine(feed: Bool) throws -> CollectionEngine {
    var routes = [("entity=podcast&", try fixture("itunes-shows-methods-of-rationality"))]
    if feed {
      routes.append(("feed.podbean.com", try fixture("rss-hpmor-audiobook", extension: "xml")))
    } else {
      routes.append(("itunes.apple.com/lookup", try fixture("itunes-lookup-hpmor-episodes")))
    }
    return CollectionEngine(transport: RoutingTransport(routes), languages: ["en"])
  }

  private func collectPodcast(feed: Bool) async throws -> FoundCollection? {
    try await podcastEngine(feed: feed).collect(
      CollectionOffer(
        kind: .podcast, title: "Harry Potter and The Methods of Rationality Audiobook",
        sourceID: SourceID.itunesShow.id(1_465_181_848)))
  }

  /// The publisher's own artwork, from the show's feed: Apple's may only be shown next to a
  /// way to its store.
  @Test func aPodcastHasItsFeedsArtwork() async throws {
    let found = try await collectPodcast(feed: true)

    let artwork = URL(
      string: "https://pbcdn1.podbean.com/imglogo/image-logo/4927577/HPMOR_carrot_small7x1jk.jpg")
    #expect(found?.coverURL == artwork)
    // Each episode: its own artwork from the feed, else the show's.
    let covers = found?.slots.compactMap(\.coverURL) ?? []
    #expect(covers.count == found?.slots.count)
    #expect(covers.allSatisfy { $0.host() == "pbcdn1.podbean.com" })
    #expect(covers.contains { $0.absoluteString.contains("/ep-logo/") })
  }

  /// A feed that can't be read: Apple's artwork, the only one there is.
  @Test func withoutItsFeedAPodcastHasApplesArtwork() async throws {
    let found = try await collectPodcast(feed: false)

    #expect(found?.coverURL?.host() == "is1-ssl.mzstatic.com")
    #expect(found?.slots.first?.coverURL?.host() == "is1-ssl.mzstatic.com")
  }

  @Test func aTVShowHasItsPoster() async throws {
    let engine = CollectionEngine(
      transport: RoutingTransport([
        ("search/shows", try fixture("tvmaze-the-office")),
        (
          "shows/526",
          Data(
            #"{"status":"Ended","_embedded":{"episodes":[{"id":1,"season":1,"number":1,"name":"Pilot","runtime":22}]}}"#
              .utf8)
        ),
      ]), languages: ["en"])

    let found = try await engine.collect(
      CollectionOffer(kind: .series, title: "The Office", sourceID: SourceID.tvmaze.id(526)))

    #expect(
      found?.coverURL
        == URL(string: "https://static.tvmaze.com/uploads/images/medium_portrait/481/1204342.jpg"))
  }

  /// One feature film by Q51559, and the person's own item with or without a photo.
  private func directorEngine(photo: String?) -> CollectionEngine {
    let image =
      photo.map {
        #""P18":[{"mainsnak":{"datavalue":{"type":"string","value":"\#($0)"}}}]"#
      } ?? ""
    return CollectionEngine(
      transport: RoutingTransport([
        (
          "ids=Q51559&",
          Data(#"{"entities":{"Q51559":{"id":"Q51559","claims":{\#(image)}}}}"#.utf8)
        ),
        (
          "props=labels",
          Data(
            #"""
            {"entities":{"Q11424":{"id":"Q11424","labels":{"en":{"language":"en","value":"film"}}}}}
            """#.utf8)
        ),
        ("srsearch", Data(#"{"query":{"search":[{"title":"Q10"}]}}"#.utf8)),
        (
          "wbgetentities",
          Data(
            #"""
            {"entities":{"Q10":{"id":"Q10","labels":{"en":{"language":"en","value":"12 Angry Men"}},
             "claims":{"P31":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q11424"}}}}],
              "P2047":[{"mainsnak":{"datavalue":{"type":"quantity","value":{"amount":"+96","unit":"http://www.wikidata.org/entity/Q7727"}}}}]}}}}
            """#.utf8)
        ),
      ]), languages: ["en"])
  }

  @Test func aDirectorHasTheirPhotoFromCommons() async throws {
    let found = try await directorEngine(photo: "Sidney Lumet 1.jpg").collect(
      CollectionOffer(kind: .director, title: "Sidney Lumet", sourceID: "Q51559"))

    #expect(found?.slots.map(\.title) == ["12 Angry Men"])
    #expect(
      found?.coverURL
        == URL(
          string:
            "https://commons.wikimedia.org/wiki/Special:FilePath/Sidney%20Lumet%201.jpg?width=600"))
  }

  /// No free photo: no cover (a plain square), never someone else's.
  @Test func aPersonWithoutAPhotoHasNone() async throws {
    let found = try await directorEngine(photo: nil).collect(
      CollectionOffer(kind: .director, title: "Sidney Lumet", sourceID: "Q51559"))

    #expect(found?.slots.count == 1)
    #expect(found?.coverURL == nil)
  }

  /// A series' cover is its first book's or film's; when that one has none, the next that has.
  @Test func aSeriesHasItsFirstEntrysCover() {
    func slot(_ number: Int, cover: String?) -> CollectionSlot {
      CollectionSlot(
        id: "wikidata:Q\(number)", title: "Book \(number)", mediaType: .book,
        place: Double(number), coverURL: cover.flatMap(URL.init(string:)))
    }

    let first = slot(1, cover: "https://a/1.jpg")
    let second = slot(2, cover: "https://a/2.jpg")

    #expect(CollectionEngine.firstCover([first, second]) == first.coverURL)
    #expect(CollectionEngine.firstCover([slot(1, cover: nil), second]) == second.coverURL)
    #expect(CollectionEngine.firstCover([slot(1, cover: nil)]) == nil)
  }
}

/// The cover a collection was collected with is kept and shown on its wall. One kept before
/// collections had covers shows its first slot's cover (a show's artwork, a series' first
/// book); a writer's or director's shows none rather than one of their books.
@MainActor
@Suite struct KeptCollectionCoverTests {
  private let art = URL(string: "https://covers.example/acquired.jpg")!
  private let episodeArt = URL(string: "https://covers.example/episode.jpg")!

  private func slots(_ mediaType: MediaType, cover: URL?) -> [CollectionSlot] {
    [
      CollectionSlot(id: "a", title: "One", mediaType: mediaType, coverURL: nil),
      CollectionSlot(id: "b", title: "Two", mediaType: mediaType, coverURL: cover),
    ]
  }

  @Test func aCollectionKeepsItsCover() throws {
    let journal = try makeJournal()

    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:1",
        slots: slots(.podcastEpisode, cover: episodeArt), coverURL: art))

    #expect(try journal.collection(id)?.coverURL == art)
  }

  @Test func oneKeptWithoutACoverShowsItsFirstSlotsCover() throws {
    let journal = try makeJournal()

    let id = try journal.addCollection(
      FoundCollection(
        kind: .bookSeries, title: "Keeper of the Lost Cities", sourceID: "wikidata:Q56307612",
        slots: slots(.book, cover: episodeArt)))

    #expect(try journal.collection(id)?.coverURL == episodeArt)
  }

  @Test func aPersonWithoutAPhotoShowsNoneOfTheirWorks() throws {
    let journal = try makeJournal()

    let id = try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Haruki Murakami", sourceID: "wikidata:Q134798",
        slots: slots(.book, cover: episodeArt)))

    #expect(try journal.collection(id)?.coverURL == nil)
  }
}
