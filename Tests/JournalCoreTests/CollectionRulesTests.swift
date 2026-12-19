import Foundation
import Testing

@testable import JournalCore

/// The pieces of the collection engine that decide matches and order, on
/// recorded Wikidata and Apple answers. The live rules are measured by the collection benchmark.
@Suite struct CollectionRulesTests {
  @Test func titlesMatchAcrossArticlesPunctuationAndSeriesPrefixes() {
    #expect(TitleKey.of("The Brothers Karamazov") == TitleKey.of("brothers karamazov"))
    #expect(TitleKey.of("Chapterhouse: Dune") != TitleKey.of("Dune"))
    #expect(
      TitleKey.variants("Mistborn: The Well of Ascension").contains(
        TitleKey.of("The Well of Ascension")))
    #expect(
      TitleKey.variants("Evershore (Skyward Flight: Novella 3)").contains(TitleKey.of("Evershore")))
  }

  /// Open Library lists many Russian classics under their pre-1918 spelling.
  @Test func oldAndNewRussianSpellingsAreTheSameTitle() {
    #expect(TitleKey.of("Записки изъ подполья") == TitleKey.of("Записки из подполья"))
    #expect(TitleKey.of("Бѣсы") == TitleKey.of("Бесы"))
    #expect(TitleKey.of("Игрокъ") == TitleKey.of("Игрок"))
    #expect(TitleKey.of("Объ этомъ") == TitleKey.of("Об этом"))
  }

  /// Open Library keeps a cataloguer's case: English titles get title case, others only a capital.
  @Test func openLibraryTitlesAreCasedByTheirLanguage() {
    #expect(WikidataWorks.titleCased("The money culture", english: true) == "The Money Culture")
    #expect(WikidataWorks.titleCased("New New Thing, The", english: true) == "The New New Thing")
    #expect(
      WikidataWorks.titleCased("die Welt von gestern", english: false) == "Die Welt von gestern")
  }

  /// Open Library sometimes files a title under its noun: "New New Thing, The".
  @Test func aTrailingArticleIsTheSameTitle() {
    #expect(TitleKey.of("New New Thing, The") == TitleKey.of("The New New Thing"))
    #expect(TitleKey.of("Room with a View, A") == TitleKey.of("A Room with a View"))
    #expect(TitleKey.of("Eats, Shoots and Leaves") != TitleKey.of("Shoots and Leaves"))
  }

  @Test func appleMayDropAShortSeriesPrefixButNotALongOne() {
    let sold = [
      TitleKey.of("The Knights of Crystallia"): 2016, TitleKey.of("The Way of Kings"): 2010,
    ]

    #expect(
      AppleBooksCatalog.year(
        of: TitleKey.variants("Alcatraz Versus the Knights of Crystallia"), in: sold) == 2016)
    #expect(
      AppleBooksCatalog.year(
        of: TitleKey.variants("Deleted Scenes from the 2002 Version of The Way of Kings"),
        in: sold) == nil)
  }

  /// A book Apple sells without a release date is sold, its year unknown; another edition's
  /// year wins over it.
  @Test func appleSellingABookWithoutADateIsSoldWithNoYear() async {
    let json = #"""
      {"results":[
        {"trackName":"The Undated Book","artistName":"Ann Author"},
        {"trackName":"The Dated Book","artistName":"Ann Author"},
        {"trackName":"The Dated Book","artistName":"Ann Author","releaseDate":"2011-05-01T07:00:00Z"}
      ]}
      """#
    let apple = AppleBooksCatalog(
      transport: FakeTransport(Data(json.utf8)), author: "Ann Author", maxTitleChecks: 0)

    #expect(await apple.sale(["The Undated Book"]) == AppleBooksCatalog.Sale(year: nil))
    #expect(await apple.sale(["The Dated Book"]) == AppleBooksCatalog.Sale(year: 2011))
    #expect(await apple.sale(["Not Sold"]) == nil)
  }

  @Test func anItemKeepsItsSeriesNumberLanguageNeutralNameAndLengthInMinutes() throws {
    let json = #"""
      {"id":"Q1","labels":{"mul":{"language":"mul","value":"Harry Potter"}},
       "sitelinks":{"enwiki":{"site":"enwiki","title":"x"},"commonswiki":{"site":"commonswiki","title":"y"},
                    "enwikisource":{"site":"enwikisource","title":"z"}},
       "claims":{
        "P179":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q9"}}},
                 "qualifiers":{"P1545":[{"datavalue":{"type":"string","value":"2.5"}}]}}],
        "P2047":[{"mainsnak":{"datavalue":{"type":"quantity","value":{"amount":"+5400","unit":"http://www.wikidata.org/entity/Q11574"}}}}],
        "P577":[{"mainsnak":{"datavalue":{"type":"time","value":{"time":"+2020-11-17T00:00:00Z"}}}},
                {"mainsnak":{"datavalue":{"type":"time","value":{"time":"+2021-00-00T00:00:00Z"}}}}]}}
      """#

    let item = try JSONDecoder().decode(WikidataEntity.self, from: Data(json.utf8))

    #expect(item.label(in: ["en", "mul"]) == "Harry Potter")
    #expect(item.ordinal(inSeries: "Q9") == 2.5)
    #expect(item.minutes == 90)
    #expect(item.wikipediaCount == 1)
    #expect(item.published.map { Int($0) } == 2020)
  }
}

/// Wikidata's numbers are typed by anyone: an absurd length, year or language code is left out
/// rather than crashing a search or a collection.
@Suite struct WikidataOddValuesTests {
  private func entity(amount: String, year: String) throws -> WikidataEntity {
    let json = """
      {"id":"Q1","labels":{},"claims":{
        "P2047":[{"mainsnak":{"datavalue":{"type":"quantity","value":{"amount":"\(amount)","unit":"http://www.wikidata.org/entity/Q7727"}}}}],
        "P577":[{"mainsnak":{"datavalue":{"type":"time","value":{"time":"\(year)-00-00T00:00:00Z"}}}}]}}
      """
    return try JSONDecoder().decode(WikidataEntity.self, from: Data(json.utf8))
  }

  @Test(arguments: ["+1e30", "-1e30", "+1000000", "-5", "+0"])
  func anImpossibleLengthIsNoLength(amount: String) throws {
    #expect(try entity(amount: amount, year: "+2020").minutes == nil)
  }

  @Test func aRealLengthIsKept() throws {
    #expect(try entity(amount: "+95", year: "+2020").minutes == 95)
  }

  @Test func anImpossibleYearIsNoYear() throws {
    #expect(try entity(amount: "+95", year: "+99999999999999999999999").published == nil)
  }

  @Test func aLanguageCodeIsItsFirstPart() {
    #expect(WikidataWorks.baseLanguage("pt-br") == "pt")
    #expect(WikidataWorks.baseLanguage("fr") == "fr")
    #expect(WikidataWorks.baseLanguage("") == nil)
    #expect(WikidataWorks.baseLanguage("-") == nil)
  }
}

/// Wikidata refuses a busy client with an error answer ("ratelimited"), not a failed request:
/// that's retried once too, so one refusal doesn't empty a collection.
@Suite struct WikidataRetryTests {
  final class RefusesOnce: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    func data(from url: URL) async throws -> Data {
      let first = lock.withLock {
        calls += 1
        return calls == 1
      }
      return Data(
        (first
          ? #"{"error":{"code":"ratelimited","info":"Too many requests"}}"#
          : #"{"query":{"search":[{"title":"Q42"}]}}"#).utf8)
    }
  }

  @Test func anErrorAnswerIsAskedAgain() async throws {
    let ids = try await WikidataClient(transport: RefusesOnce()).items(with: "P50=Q1")

    #expect(ids == ["Q42"])
  }
}

/// A podcast's slots, oldest first: reruns and reposts left out, then each numbered — the
/// feed's own number when it numbers its episodes, otherwise its place, oldest first, bonus
/// episodes left out of the count; no place numbers when the list is only part of the show.
@Suite struct EpisodeNumberTests {
  private func episode(
    _ title: String, number: Int? = nil, season: Int? = nil, bonus: Bool = false,
    minutes: Int? = nil
  ) -> PodcastEpisode {
    PodcastEpisode(
      guid: UUID().uuidString, title: title, published: nil, durationMinutes: minutes, url: nil,
      externalID: nil, number: number, season: season, isBonus: bonus)
  }

  private func numbers(_ episodes: [PodcastEpisode], complete: Bool = true) -> [String] {
    CollectionEngine.numbered(episodes, complete: complete).map {
      let badge =
        switch $0.badge {
        case .number(let number): String(number)
        case .episode(let place): "S\(place.season) E\(place.episode)"
        case nil: "-"
        }
      return "\($0.episode.title) \(badge)"
    }
  }

  @Test func theFeedsOwnNumbersWin() {
    let episodes = [episode("A", number: 10), episode("Extra"), episode("B", number: 11)]

    #expect(numbers(episodes) == ["A 10", "Extra -", "B 11"])
  }

  @Test func withoutThemEpisodesAreCountedOldestFirstWithoutBonuses() {
    let episodes = [episode("A"), episode("Bonus", bonus: true), episode("B"), episode("C")]

    #expect(numbers(episodes) == ["A 1", "Bonus -", "B 2", "C 3"])
  }

  /// A repost of A keeps one A (the newest) and leaves no gap in the count.
  @Test func repostsAndRerunsAreLeftOutBeforeCounting() {
    let episodes = [episode("A"), episode("B"), episode("A"), episode("Encore: B"), episode("C")]

    #expect(numbers(episodes) == ["B 1", "A 2", "C 3"])
  }

  /// A recurring title at another length is another episode (a weekly "Mailbag"); at about the
  /// same length (within 2 minutes) it's a repost, the newest kept.
  @Test func aRecurringTitleAtAnotherLengthIsAnotherEpisode() {
    let episodes = [
      episode("Mailbag", minutes: 40), episode("Mailbag", minutes: 55),
      episode("Mailbag", minutes: 56),
    ]

    #expect(numbers(episodes) == ["Mailbag 1", "Mailbag 2"])
    #expect(
      CollectionEngine.numbered(episodes, complete: true).map(\.episode.durationMinutes) == [
        40, 56,
      ])
  }

  /// Acquired numbers its episodes again each season ("Seinfeld" is season 20, episode 3): the
  /// wall says so, as a TV wall does. An episode the feed doesn't number has none; one the
  /// feed numbers twice (Acquired's two "S4 E3") shows as the feed says.
  @Test func numbersWithinSeasonsAreShownWithTheirSeason() {
    let episodes = [
      episode("A", number: 1, season: 1), episode("B", number: 2, season: 1),
      episode("C", number: 1, season: 2), episode("Unnumbered", season: 2),
      episode("D", number: 2, season: 2), episode("Special", number: 2, season: 2),
    ]

    #expect(
      numbers(episodes) == [
        "A S1 E1", "B S1 E2", "C S2 E1", "Unnumbered -", "D S2 E2", "Special S2 E2",
      ])
    #expect(numbers(episodes, complete: false) == numbers(episodes))
  }

  /// Numbers that start again without seasons can't tell episodes apart: the episodes are
  /// counted instead (none when the list is partial).
  @Test func numbersThatStartAgainWithoutSeasonsAreReplacedByTheCount() {
    let episodes = [
      episode("A", number: 1), episode("B", number: 2), episode("C", number: 1),
      episode("Bonus", bonus: true), episode("D", number: 2),
    ]

    #expect(numbers(episodes) == ["A 1", "B 2", "C 3", "Bonus -", "D 4"])
    #expect(numbers(episodes, complete: false) == ["A -", "B -", "C -", "Bonus -", "D -"])
  }

  /// Apple lists only the newest 200: the oldest of them isn't episode 1.
  @Test func aPartialListHasNoPlaceNumbers() {
    #expect(numbers([episode("A"), episode("B")], complete: false) == ["A -", "B -"])
    #expect(
      numbers([episode("A", number: 700), episode("B", number: 701)], complete: false)
        == ["A 700", "B 701"])
  }
}

/// Book slots show Open Library's cover for the work, medium size.
@Suite struct BookCoverTests {
  @Test func aWorkWithACoverHasItsAddress() {
    let record = OpenLibraryCatalog.Record(editions: 12, firstYear: 1942, coverID: 8_231_856)

    #expect(record.coverURL == URL(string: "https://covers.openlibrary.org/b/id/8231856-M.jpg"))
    #expect(OpenLibraryCatalog.Record(editions: 1, firstYear: nil).coverURL == nil)
  }
}

/// A book or film series' slots carry their place in the series ("#2"): Wikidata's series
/// number when it gives one, else their place in the order the series is shown in.
@Suite struct SeriesNumberTests {
  private func book(_ id: String, _ title: String, year: Int, ordinal: String?) -> String {
    let qualifier =
      ordinal.map { #","qualifiers":{"P1545":[{"datavalue":{"type":"string","value":"\#($0)"}}]}"# }
      ?? ""
    return #"""
      "\#(id)":{"id":"\#(id)","labels":{"en":{"language":"en","value":"\#(title)"}},
        "sitelinks":{"enwiki":{"site":"enwiki","title":"a"},"frwiki":{"site":"frwiki","title":"b"}},
        "claims":{
          "P31":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q8261"}}}}],
          "P179":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"Q9"}}}\#(qualifier)}],
          "P577":[{"mainsnak":{"datavalue":{"type":"time","value":{"time":"+\#(year)-01-01T00:00:00Z"}}}}]}}
      """#
  }

  private func numbers(ordinals: [String?]) async throws -> [String] {
    let books = zip(["One", "Two", "Three"], ordinals).enumerated().map { index, pair in
      book("Q\(index + 1)", pair.0, year: 2010 + index, ordinal: pair.1)
    }
    let entities =
      [
        #""Q9":{"id":"Q9","labels":{"en":{"language":"en","value":"Trilogy"}},"sitelinks":{},"claims":{}}"#,
        #""Q8261":{"id":"Q8261","labels":{"en":{"language":"en","value":"novel"}},"sitelinks":{},"claims":{}}"#,
      ] + books
    let parts = #"{"query":{"search":[{"title":"Q1"},{"title":"Q2"},{"title":"Q3"}]}}"#
    let engine = CollectionEngine(
      transport: RoutingTransport([
        ("haswbstatement", Data(parts.utf8)),
        ("wbgetentities", Data("{\"entities\":{\(entities.joined(separator: ","))}}".utf8)),
      ]), languages: ["en"])

    let found = try await engine.collect(
      CollectionOffer(kind: .bookSeries, title: "Trilogy", sourceID: "Q9"))

    return (found?.slots ?? []).map { "\($0.title) \($0.number.map(String.init) ?? "-")" }
  }

  @Test func theSeriesOwnNumbersAreShown() async throws {
    let shown = try await numbers(ordinals: ["1", "2", "3"])

    #expect(shown == ["One 1", "Two 2", "Three 3"], "\(shown)")
  }

  @Test func withoutThemBooksAreCountedInOrder() async throws {
    let shown = try await numbers(ordinals: [nil, nil, nil])

    #expect(shown == ["One 1", "Two 2", "Three 3"], "\(shown)")
  }
}
