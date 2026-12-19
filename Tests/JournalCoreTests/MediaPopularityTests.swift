import Foundation
import Testing

@testable import JournalCore

/// Films and series carry how well known they are: a film's number of Wikipedia
/// languages, a series' TVmaze weight. Podcasts keep Apple's own popularity order.
@Suite struct MediaPopularityTests {
  @Test func filmsCarryHowManyWikipediasCoverThem() async throws {
    let search = #"""
      {"search":[{"id":"Q1","label":"Dune","description":"1984 film directed by David Lynch"},
      {"id":"Q2","label":"Dune","description":"2021 film directed by Denis Villeneuve"},
      {"id":"Q3","label":"Dune","description":"2013 short film"}]}
      """#
    let entities = #"""
      {"entities":{"Q1":{"id":"Q1","claims":{},"sitelinks":{"enwiki":{},"dewiki":{},"frwiki":{}}},
      "Q2":{"id":"Q2","claims":{},"sitelinks":{"enwiki":{},"dewiki":{},"frwiki":{},"jawiki":{},"eswiki":{}}},
      "Q3":{"id":"Q3","claims":{}}}}
      """#
    let source = WikidataFilmSource(
      transport: RoutingTransport([
        ("wbsearchentities", Data(search.utf8)), ("wbgetentities", Data(entities.utf8)),
      ]))

    let films = try await source.search("dune")

    let popularity: [Double?] = [3, 5, 0]  // no Wikipedia at all: 0
    #expect(films.map(\.popularity) == popularity)
  }

  @Test func seriesCarryTVmazesWeight() async throws {
    let json = #"""
      [{"score":1.2,"show":{"id":1,"name":"Crime & Punishment","weight":60}},
      {"score":1.1,"show":{"id":2,"name":"Crime and Punishment","weight":49}},
      {"score":1.0,"show":{"id":3,"name":"Crime and Punishment"}}]
      """#
    let source = TVmazeSeriesSource(transport: FakeTransport(Data(json.utf8)))

    let series = try await source.search("crime and punishment")

    let popularity: [Double?] = [60, 49, nil]
    #expect(series.map(\.popularity) == popularity)
  }

  @Test func theBetterKnownFilmComesFirstAmongFilmsOfTheSameName() async {
    func film(_ id: String, _ popularity: Double) -> Candidate {
      Candidate(
        title: "Dune", creator: nil, mediaType: .film, year: nil, coverURL: nil, sourceURL: nil,
        externalID: "wikidata:\(id)", popularity: popularity)
    }
    let lookup = Lookup(sources: [
      FixedSource(result: .success([film("lynch", 3), film("villeneuve", 5)]))
    ])

    let ids = await lookup.search("dune").candidates.map(\.id)

    #expect(ids == ["wikidata:villeneuve", "wikidata:lynch"])
  }
}
