import Foundation
import Testing

@testable import JournalCore

/// Films from Wikidata (free, any use): what the film is, its year, director and length. Its
/// poster comes from Apple by the iTunes ID Wikidata records (Apple's search no longer finds
/// most films, but looking one up by ID works), else a public-domain poster from Commons.
/// Recorded 30 Nov 2026 for "12 angry men".
@Suite struct WikidataFilmSourceTests {
  private func routes(appleDE: Data? = nil) throws -> [(String, Data)] {
    [
      ("wbsearchentities", try fixture("wd-search-12-angry-men")),
      ("props=claims", try fixture("wd-films-12-angry-men")),
      ("props=labels", try fixture("wd-directors-12-angry-men")),
      ("country=DE", try appleDE ?? fixture("itunes-lookup-12-angry-men-de")),
      ("country=US", Data(#"{"resultCount":0,"results":[]}"#.utf8)),
    ]
  }

  /// Its names in mull's other languages and its aliases come along, so a film found by one of
  /// them ("le parrain") isn't taken for a hit that matches nothing.
  @Test func aFilmKeepsItsOtherNames() async throws {
    let film = #"""
      {"entities":{"Q47703":{"id":"Q47703",
        "labels":{"en":{"language":"en","value":"The Godfather"},"fr":{"language":"fr","value":"Le Parrain"}},
        "aliases":{"en":[{"language":"en","value":"Godfather"}],"de":[{"language":"de","value":"Der Pate"}]},
        "descriptions":{"en":{"language":"en","value":"1972 film directed by Francis Ford Coppola"}},
        "sitelinks":{},"claims":{}}}}
      """#
    let source = WikidataFilmSource(
      transport: RoutingTransport([
        (
          "wbsearchentities",
          Data(
            #"""
            {"search":[{"id":"Q47703","label":"The Godfather","description":"1972 film",
              "match":{"type":"label","language":"fr","text":"Le Parrain"}}]}
            """#.utf8)
        ),
        ("props=claims", Data(film.utf8)),
      ]), country: "US")

    let godfather = try #require(try await source.search("le parrain").first)

    #expect(Set(godfather.alsoKnownAs) == ["Le Parrain", "Godfather", "Der Pate"])
  }

  /// The name search matches labels in any language ("el padrino"): the one it matched counts.
  @Test func theNameTheSearchMatchedIsKept() async throws {
    let source = WikidataFilmSource(
      transport: RoutingTransport([
        (
          "wbsearchentities",
          Data(
            #"""
            {"search":[{"id":"Q47703","label":"The Godfather","description":"1972 film",
              "match":{"type":"label","language":"es","text":"El padrino"}}]}
            """#.utf8)
        ),
        ("props=claims", Data(#"{"entities":{"Q47703":{"id":"Q47703"}}}"#.utf8)),
      ]), country: "US")

    let godfather = try #require(try await source.search("el padrino").first)

    #expect(godfather.alsoKnownAs == ["El padrino"])
  }

  @Test func onlyFilmsComeBackWithYearDirectorAndLength() async throws {
    let source = WikidataFilmSource(transport: RoutingTransport(try routes()), country: "DE")

    let films = try await source.search("12 angry men")

    #expect(films.map(\.title) == ["12 Angry Men", "12 Angry Men"])
    #expect(films.map(\.year) == [1957, 1997])
    #expect(films.map(\.creator) == ["Sidney Lumet", "William Friedkin"])
    #expect(films.map(\.durationMinutes) == [95, 113])
    #expect(films.allSatisfy { $0.mediaType == .film })
    #expect(films.first?.externalID == "wikidata:Q2345")
  }

  @Test func aPublicDomainPosterFromCommonsComesFirst() async throws {
    let transport = RoutingTransport(try routes())
    let films = try await WikidataFilmSource(transport: transport, country: "DE")
      .search("12 angry men")

    #expect(
      films.first?.coverURL?.absoluteString
        == "https://commons.wikimedia.org/wiki/Special:FilePath/12%20Angry%20Men%20(1957%20film%20poster).jpg?width=600"
    )
    #expect(films.first?.sourceURL?.absoluteString == "https://www.wikidata.org/wiki/Q2345")
    #expect(films.last?.coverURL == nil)  // no free poster, no Apple ID: the lettered cover
    // A film with a free poster needs no Apple lookup.
    #expect(!transport.requested.contains { $0.host() == "itunes.apple.com" })
  }

  @Test func withoutAFreePosterApplesStoreGivesOneWithItsLink() async throws {
    let noFreePoster = try #require(
      String(data: try fixture("wd-films-12-angry-men"), encoding: .utf8)
    ).replacingOccurrences(of: "1957 film poster", with: "1957 film still")
    var routes = try routes()
    routes[1] = ("props=claims", Data(noFreePoster.utf8))

    let lumet = try #require(
      try await WikidataFilmSource(transport: RoutingTransport(routes), country: "DE")
        .search("12 angry men").first)

    #expect(lumet.coverURL?.host()?.hasSuffix("mzstatic.com") == true)
    #expect(lumet.coverURL?.absoluteString.hasSuffix("600x600bb.jpg") == true)
    #expect(lumet.sourceURL?.absoluteString.hasPrefix("https://itunes.apple.com/de/movie/") == true)
  }

  @Test func appleNotAnsweringStillGivesTheFilms() async throws {
    let transport = RoutingTransport(Array(try routes().prefix(3)))
    let films = try await WikidataFilmSource(transport: transport, country: "DE")
      .search("12 angry men")
    #expect(films.count == 2)
  }

  @Test func theDirectorIsReadFromTheDescriptionWithoutAnotherRequest() async throws {
    #expect(
      WikidataFilmSource.director(inDescription: "2023 film by Christopher Nolan")
        == "Christopher Nolan")
    #expect(
      WikidataFilmSource.director(
        inDescription: "1997 television film directed by William Friedkin")
        == "William Friedkin")
    #expect(WikidataFilmSource.director(inDescription: "documentary film") == nil)

    let transport = RoutingTransport(try routes())
    _ = try await WikidataFilmSource(transport: transport, country: "DE").search("12 angry men")
    #expect(!transport.requested.contains { $0.absoluteString.contains("props=labels") })
  }

  @Test func pornographicFilmsAreLeftOut() async throws {
    // "breaking bad": El Camino (2019) and a pornographic parody, Breaking Bad XXX (2012).
    let none = Data(#"{"resultCount":0,"results":[]}"#.utf8)
    let transport = RoutingTransport([
      ("wbsearchentities", try fixture("wd-search-breaking-bad")),
      ("props=claims", try fixture("wd-films-breaking-bad")),
      ("props=labels", Data(#"{"entities":{}}"#.utf8)),
      ("itunes.apple.com", none),
    ])

    let films = try await WikidataFilmSource(transport: transport, country: "DE")
      .search("breaking bad")

    #expect(films.map(\.title) == ["El Camino: A Breaking Bad Movie"])
  }

  @Test func returnPicksTheFilmWhenTitleAndDirectorAreTyped() {
    let film = Candidate(
      title: "Dune", creator: "Denis Villeneuve", mediaType: .film, year: 2021, coverURL: nil,
      sourceURL: nil, externalID: "wikidata:1")
    let book = Candidate(
      title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: nil,
      sourceURL: nil, externalID: "openlibrary:1")

    #expect(Lookup.defaultPick(query: "dune villeneuve", candidates: [book, film]) == 1)
  }
}

/// Wikidata's name search only matches the start of a name, so "sunrise on the reaping" missed
/// "The Hunger Games: Sunrise on the Reaping" (1 Dec 2026). A full-text search among films
/// finds it. Recorded 1 Dec 2026.
@Suite struct WikidataFullTextFilmTests {
  private func routes() throws -> [(String, Data)] {
    [
      ("wbsearchentities", try fixture("wd-search-sunrise-on-the-reaping")),
      ("list=search", try fixture("wd-fulltext-sunrise-on-the-reaping")),
      ("props=claims", try fixture("wd-films-sunrise-on-the-reaping")),
    ]
  }

  @Test func aFilmIsFoundByWordsInsideItsTitle() async throws {
    let source = WikidataFilmSource(transport: RoutingTransport(try routes()), country: "US")

    let films = try await source.search("sunrise on the reaping")

    #expect(films.map(\.title) == ["The Hunger Games: Sunrise on the Reaping"])
    #expect(films.first?.year == 2026)
    #expect(films.first?.creator == "Francis Lawrence")
  }

  @Test func theNameSearchAloneStillWorksWhenFullTextFails() async throws {
    let routes = try [
      ("wbsearchentities", fixture("wd-search-12-angry-men")),
      ("props=claims", fixture("wd-films-12-angry-men")),
      ("props=labels", fixture("wd-directors-12-angry-men")),
    ]
    let films = try await WikidataFilmSource(transport: RoutingTransport(routes), country: "US")
      .search("12 angry men")

    #expect(films.map(\.title) == ["12 Angry Men", "12 Angry Men"])
  }
}
