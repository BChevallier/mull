import Foundation
import Testing

@testable import JournalCore

/// The "Collect" offer in the add field: at most one, only for a close match on a
/// name, on recorded answers. A loose search stays about single items.
@Suite struct CollectOfferTests {
  private func search(_ hits: [(id: String, label: String, description: String)]) -> Data {
    let rows = hits.map {
      #"{"id":"\#($0.id)","label":"\#($0.label)","description":"\#($0.description)","match":{"type":"label","text":"\#($0.label)"}}"#
    }
    return Data("{\"search\":[\(rows.joined(separator: ","))]}".utf8)
  }

  /// People are humans (Q5); nothing here is a series, so the series check finds none.
  private func engine(
    _ hits: [(id: String, label: String, description: String)], humans: Set<String>? = nil
  ) -> CollectionEngine {
    let people = (humans ?? Set(hits.map(\.id))).map {
      #""\#($0)":{"id":"\#($0)","sitelinks":{},"claims":{"P31":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q5"}}}}]}}"#
    }
    return CollectionEngine(
      transport: RoutingTransport([
        ("wbsearchentities", search(hits)),
        ("wbgetentities", Data("{\"entities\":{\(people.joined(separator: ","))}}".utf8)),
      ]), languages: ["en"])
  }

  private let murakami = [
    (id: "Q134798", label: "Haruki Murakami", description: "Japanese writer (born 1949)"),
    (id: "Q1", label: "Haruki Murakami bibliography", description: "Wikimedia list article"),
  ]

  private func show(_ title: String, podcast: Bool) -> Candidate {
    Candidate(
      title: title, creator: title, mediaType: podcast ? .podcastEpisode : .series, year: nil,
      coverURL: nil, sourceURL: nil, externalID: podcast ? "itunes:1" : "tvmaze:1",
      isPodcastShow: podcast)
  }

  @Test func anAuthorsFullNameOffersTheirBooks() async {
    let offer = await engine(murakami).offer(for: "haruki murakami", hits: [], medium: nil)

    #expect(offer == CollectionOffer(kind: .author, title: "Haruki Murakami", sourceID: "Q134798"))
  }

  /// A surname alone isn't a close match yet (several Murakamis write).
  @Test func aSurnameAloneOffersNothing() async {
    #expect(await engine(murakami).offer(for: "murakami", hits: [], medium: nil) == nil)
  }

  @Test func anAliasIsAName() async {
    let rows =
      #"{"search":[{"id":"Q36322","label":"Jane Austen","description":"English novelist","match":{"type":"alias","text":"Austen, Jane"}}]}"#
    let people =
      #"{"entities":{"Q36322":{"id":"Q36322","sitelinks":{},"claims":{"P31":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q5"}}}}]}}}}"#
    let engine = CollectionEngine(
      transport: RoutingTransport([
        ("wbsearchentities", Data(rows.utf8)), ("wbgetentities", Data(people.utf8)),
      ]), languages: ["en"])

    #expect(await engine.offer(for: "austen, jane", hits: [], medium: nil)?.title == "Jane Austen")
  }

  @Test func aLooseSearchOffersNothing() async {
    let offer = await engine(murakami).offer(for: "haruki murakami books", hits: [], medium: nil)

    #expect(offer == nil)
  }

  @Test func anotherMediumOffersNothing() async {
    let offer = await engine(murakami).offer(for: "haruki murakami", hits: [], medium: .film)

    #expect(offer == nil)
  }

  /// The boy wizard's description names his author: he isn't one.
  @Test func aFictionalCharacterIsNoAuthor() async {
    let potter = [
      (
        id: "Q216930", label: "Harry Potter",
        description: "character created by author J. K. Rowling"
      )
    ]

    let offer = await engine(potter, humans: []).offer(for: "harry potter", hits: [], medium: nil)

    #expect(offer == nil)
  }

  @Test func aDirectorsNameOffersTheirFilms() async {
    let nolan = [
      (id: "Q25191", label: "Christopher Nolan", description: "British-American filmmaker")
    ]

    let offer = await engine(nolan).offer(for: "Christopher Nolan", hits: [], medium: nil)

    #expect(offer?.kind == .director)
  }

  @Test func aPodcastsExactNameOffersItsEpisodes() async {
    let hits = [show("Acquired", podcast: true)]

    let offer = await engine([]).offer(for: "acquired", hits: hits, medium: nil)

    #expect(offer == CollectionOffer(kind: .podcast, title: "Acquired", sourceID: "itunes:1"))
  }

  @Test func aSeriesExactNameOffersItsEpisodes() async {
    let hits = [show("Breaking Bad", podcast: false)]

    let offer = await engine([]).offer(for: "breaking bad", hits: hits, medium: nil)

    #expect(offer?.kind == .series)
  }

  /// One rule for every place that offers a show: the add field's row and the show sheet.
  @Test func aShowHitIsOfferedAsItsKindUnderItsID() {
    #expect(
      CollectionOffer(show: show("Acquired", podcast: true))
        == CollectionOffer(kind: .podcast, title: "Acquired", sourceID: "itunes:1"))
    #expect(
      CollectionOffer(show: show("Breaking Bad", podcast: false))
        == CollectionOffer(kind: .series, title: "Breaking Bad", sourceID: "tvmaze:1"))
    let book = Candidate(
      title: "Dune", creator: "Frank Herbert", mediaType: .book, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "openlibrary:/works/OL1W")
    #expect(CollectionOffer(show: book) == nil)
  }

  @Test func aShowWhoseNameOnlyStartsLikeItOffersNothing() async {
    let hits = [show("Acquired Taste", podcast: true)]

    let offer = await engine([]).offer(for: "acquired", hits: hits, medium: nil)

    #expect(offer == nil)
  }

  /// "The Godfather" is Puzo's novels and Coppola's films: the better known (more Wikipedias).
  @Test func aNameThatIsBothSeriesOffersTheBetterKnown() async {
    func series(_ id: String, _ description: String, type: String, wikis: Int) -> String {
      let links = (0..<wikis).map { #""w\#($0)wiki":{"site":"w\#($0)wiki","title":"t"}"# }
      return #"""
        "\#(id)":{"id":"\#(id)","labels":{"en":{"language":"en","value":"The Godfather"}},
          "descriptions":{"en":{"language":"en","value":"\#(description)"}},
          "sitelinks":{\#(links.joined(separator: ","))},
          "claims":{"P31":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"\#(type)"}}}}]}}
        """#
    }
    let entities = [
      series("Q20655440", "series of novels", type: "Q277759", wikis: 3),
      series("Q1139", "American crime film series", type: "Q24856", wikis: 40),
      #""Q277759":{"id":"Q277759","labels":{"en":{"language":"en","value":"book series"}},"sitelinks":{},"claims":{}}"#,
      #""Q24856":{"id":"Q24856","labels":{"en":{"language":"en","value":"film series"}},"sitelinks":{},"claims":{}}"#,
    ]
    let engine = CollectionEngine(
      transport: RoutingTransport([
        (
          "wbsearchentities",
          search([
            (id: "Q20655440", label: "The Godfather", description: "series of novels"),
            (id: "Q1139", label: "The Godfather", description: "American crime film series"),
          ])
        ),
        ("wbgetentities", Data("{\"entities\":{\(entities.joined(separator: ","))}}".utf8)),
      ]), languages: ["en"])

    #expect(await engine.offer(for: "the godfather", hits: [], medium: nil)?.kind == .filmSeries)
    #expect(await engine.offer(for: "the godfather", hits: [], medium: .book)?.kind == .bookSeries)
  }

  /// A little-known writer shares the name: the far better known series wins.
  @Test func aBookSeriesNameOffersItsBooks() async {
    let entities = #"""
      {"entities":{
        "Q8337":{"id":"Q8337","labels":{"en":{"language":"en","value":"Harry Potter"}},
          "descriptions":{"en":{"language":"en","value":"series of fantasy novels by J. K. Rowling"}},
          "sitelinks":{"enwiki":{"site":"enwiki","title":"a"},"frwiki":{"site":"frwiki","title":"b"}},
          "claims":{"P31":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q277759"}}}}]}},
        "Q17146193":{"id":"Q17146193","labels":{"en":{"language":"en","value":"Harry Potter"}},
          "sitelinks":{},"claims":{"P31":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q5"}}}}]}},
        "Q277759":{"id":"Q277759","labels":{"en":{"language":"en","value":"book series"}},"sitelinks":{},"claims":{}}
      }}
      """#
    let engine = CollectionEngine(
      transport: RoutingTransport([
        (
          "wbsearchentities",
          search([
            (id: "Q17146193", label: "Harry Potter", description: "British writer"),
            (id: "Q8337", label: "Harry Potter", description: "series of fantasy novels"),
          ])
        ),
        ("wbgetentities", Data(entities.utf8)),
      ]), languages: ["en"])

    let offer = await engine.offer(for: "harry potter", hits: [], medium: nil)

    #expect(offer == CollectionOffer(kind: .bookSeries, title: "Harry Potter", sourceID: "Q8337"))
  }

  /// A series typed in another word form (a plural) is still named; a part of its name isn't.
  /// Wikidata's name search misses other word forms; its full-text search finds them.
  @Test(arguments: [
    ("keepers of the lost cities", true), ("keeper of the lost cities", true),
    ("lost cities", false), ("keeper of lost", false),
  ])
  func aSeriesInAnotherWordFormIsStillOffered(typed: String, offered: Bool) async {
    let entities = #"""
      {"entities":{
        "Q56307612":{"id":"Q56307612","labels":{"en":{"language":"en","value":"Keeper of the Lost Cities"}},
          "descriptions":{"en":{"language":"en","value":"series of children's books"}},
          "sitelinks":{"enwiki":{"site":"enwiki","title":"a"}},
          "claims":{"P31":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q1667921"}}}}]}},
        "Q1667921":{"id":"Q1667921","labels":{"en":{"language":"en","value":"novel series"}},"sitelinks":{},"claims":{}}
      }}
      """#
    // As Wikidata answers: its name search misses a plural; its full-text search, which
    // matches word forms, finds the series.
    let exact = TitleKey.of(typed) == TitleKey.of("Keeper of the Lost Cities")
    let named =
      exact ? [(id: "Q56307612", label: "Keeper of the Lost Cities", description: "")] : []
    let engine = CollectionEngine(
      transport: RoutingTransport([
        ("wbsearchentities", search(named)),
        ("list=search", Data(#"{"query":{"search":[{"title":"Q56307612"}]}}"#.utf8)),
        ("wbgetentities", Data(entities.utf8)),
      ]), languages: ["en"])

    let offer = await engine.offer(for: typed, hits: [], medium: nil)

    #expect(
      offer
        == (offered
          ? CollectionOffer(
            kind: .bookSeries, title: "Keeper of the Lost Cities", sourceID: "Q56307612") : nil))
  }
}

/// Shows are asked for directly (Apple's podcast search, TVmaze), not only among the visible
/// hits, where books and films come first.
@Suite struct CollectShowOfferTests {
  private func podcast(_ title: String, id: Int) -> String {
    #"{"wrapperType":"track","kind":"podcast","collectionId":\#(id),"trackId":\#(id),"artistName":"Host","collectionName":"\#(title)","trackName":"\#(title)","feedUrl":"https://example.com/\#(id).rss","trackCount":100}"#
  }
  private func tv(_ name: String, id: Int, weight: Int) -> String {
    #"{"score":1,"show":{"id":\#(id),"name":"\#(name)","type":"Scripted","weight":\#(weight),"network":{"name":"HBO"}}}"#
  }
  private func engine(podcasts: [String], series: [String]) -> CollectionEngine {
    CollectionEngine(
      transport: RoutingTransport([
        ("wbsearchentities", Data(#"{"search":[]}"#.utf8)),
        ("wbgetentities", Data(#"{"entities":{}}"#.utf8)),
        (
          "itunes.apple.com/search", Data("{\"results\":[\(podcasts.joined(separator: ","))]}".utf8)
        ),
        ("api.tvmaze.com", Data("[\(series.joined(separator: ","))]".utf8)),
      ]), languages: ["en"])
  }

  @Test func aPodcastIsOfferedEvenWhenTheHitsDontShowIt() async {
    let engine = engine(podcasts: [podcast("Acquired", id: 1)], series: [])

    let offer = await engine.offer(for: "acquired", hits: [], medium: nil)

    #expect(offer?.kind == .podcast)
    #expect(offer?.title == "Acquired")
  }

  /// "Dan Carlin's Hardcore History" is what people call "Hardcore History".
  @Test func aHostsNameBeforeTheTitleStillMatches() async {
    let engine = engine(
      podcasts: [
        podcast("Dan Carlin's Hardcore History: Addendum", id: 2),
        podcast("Dan Carlin's Hardcore History", id: 1),
      ], series: [])

    let offer = await engine.offer(for: "hardcore history", hits: [], medium: nil)

    #expect(offer?.title == "Dan Carlin's Hardcore History")
  }

  /// "Serial" is the podcast; a little-known TV series of that name isn't what's meant. A well
  /// known one is ("Breaking Bad").
  @Test func aPodcastBeatsALittleKnownSeriesButNotAWellKnownOne() async {
    let serial = engine(
      podcasts: [podcast("Serial", id: 1)], series: [tv("Serial", id: 9, weight: 35)])
    let breakingBad = engine(
      podcasts: [podcast("Breaking Bad", id: 1)], series: [tv("Breaking Bad", id: 169, weight: 100)]
    )

    #expect(await serial.offer(for: "serial", hits: [], medium: nil)?.kind == .podcast)
    #expect(await breakingBad.offer(for: "breaking bad", hits: [], medium: nil)?.kind == .series)
  }
}
