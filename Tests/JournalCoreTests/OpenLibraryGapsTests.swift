import Foundation
import Testing

@testable import JournalCore

private func entity(_ id: String, label: String, claims: String, sitelinks: Int = 0) -> String {
  let links = (0..<sitelinks).map { #""w\#($0)wiki":{"site":"w\#($0)wiki","title":"t"}"# }
  return #"""
    "\#(id)":{"id":"\#(id)","labels":{"en":{"language":"en","value":"\#(label)"}},
     "sitelinks":{\#(links.joined(separator: ","))},"claims":{\#(claims)}}
    """#
}
private func item(_ property: String, _ id: String) -> String {
  #""\#(property)":[{"mainsnak":{"datavalue":{"type":"wikibase-entityid","value":{"id":"\#(id)"}}}}]"#
}
private func doc(
  _ title: String, editions: Int, year: Int, language: String = "eng",
  author: String = "OL383719A"
) -> String {
  #"{"key":"/works/OL\#(abs(title.hashValue))W","title":"\#(title)","edition_count":\#(editions),"first_publish_year":\#(year),"author_key":["\#(author)"],"author_name":["\#(author)"],"language":["\#(language)"]}"#
}

/// Wikidata doesn't know every book of a living author: Michael Lewis's "The Money Culture" and
/// "Home Game" have no item there. Open Library, asked by the author's own ID (not their name,
/// which they share with a naval historian), fills the gap with well-published books only.
@Suite struct OpenLibraryGapsTests {
  private var transport: RoutingTransport {
    let entities = [
      entity(
        "Q311654", label: "Michael Lewis",
        claims: item("P103", "Q1860") + ","
          + #""P648":[{"mainsnak":{"datavalue":{"type":"string","value":"OL2649700A"}}}]"#),
      entity(
        "Q1138394", label: "Moneyball",
        claims: item("P31", "Q571") + ","
          + #""P577":[{"mainsnak":{"datavalue":{"type":"time","value":{"time":"+2003-06-17T00:00:00Z"}}}}]"#,
        sitelinks: 6),
      // An anthology he edited: left out on Wikidata's side, so Open Library mustn't bring it back.
      entity(
        "Q9", label: "Panic", claims: item("P31", "Q571") + "," + item("P98", "Q311654"),
        sitelinks: 1),
      entity("Q571", label: "book", claims: ""),
      entity(
        "Q1860", label: "English",
        claims: #""P424":[{"mainsnak":{"datavalue":{"type":"string","value":"en"}}}]"#),
    ]
    let docs = [
      doc("The big short", editions: 30, year: 2010),
      doc("Liar's Poker", editions: 26, year: 1989),
      doc("New New Thing, The", editions: 18, year: 1999),
      doc("Moneyball", editions: 16, year: 2003),
      doc("The money culture", editions: 11, year: 1991),
      doc("Home Game", editions: 8, year: 2009),
      doc("Losers by a Nose", editions: 7, year: 1997),
      doc("Panic", editions: 9, year: 2008),
      // Too little published, a translation, a gathering, someone else's book with a foreword.
      doc("Poisoning the ivy", editions: 3, year: 1997),
      doc("Rebelión en la bolsa", editions: 9, year: 2011, language: "spa"),
      doc("Liar's Poker / The Big Short", editions: 9, year: 2015),
      doc("Animal Liberation Now", editions: 9, year: 2023, author: "OL1A"),
    ]
    return RoutingTransport([
      ("list=search", Data(#"{"query":{"search":[{"title":"Q1138394"},{"title":"Q9"}]}}"#.utf8)),
      ("wbgetentities", Data("{\"entities\":{\(entities.joined(separator: ","))}}".utf8)),
      (
        "openlibrary.org/authors/OL2649700A",
        Data(#"{"type":{"key":"/type/redirect"},"location":"/authors/OL383719A"}"#.utf8)
      ),
      ("author_key", Data("{\"docs\":[\(docs.joined(separator: ","))]}".utf8)),
      ("openlibrary.org/search.json", Data(#"{"docs":[]}"#.utf8)),
      ("itunes.apple.com", Data(#"{"results":[]}"#.utf8)),
    ])
  }

  /// Apple throttling its search (a routine 403) doesn't hold a refresh back: its sales check
  /// is a best-effort filter.
  @Test func appleThrottlingStillCompletes() async throws {
    let works = WikidataWorks(
      transport: FailingRoute(transport, failing: "itunes.apple.com", status: 403),
      languages: ["en"])

    let books = try await works.authorBooks("Q311654", name: "Michael Lewis")

    #expect(books.isComplete)
  }

  @Test func wellPublishedBooksWikidataLacksAreAdded() async throws {
    let works = WikidataWorks(transport: transport, languages: ["en"])

    let slots = try await works.authorBooks("Q311654", name: "Michael Lewis").slots

    #expect(
      slots.map(\.title) == [
        "Liar's Poker", "The Money Culture", "Losers by a Nose", "The New New Thing", "Moneyball",
        "Home Game", "The Big Short",
      ])
    #expect(slots.map(\.year) == [1989, 1991, 1997, 1999, 2003, 2009, 2010])
    // The ID search gives a logged book, so logging it from search lights its slot.
    #expect(slots.first?.id.hasPrefix("openlibrary:/works/OL") == true)
  }
}

/// A Japanese author's little-known work that was never translated ("Uten Enten", a travel book
/// with three Wikipedia articles) isn't on an English reader's wall; one with an English edition
/// ("Novelist as a Vocation") is.
@Suite struct UntranslatedWorksTests {
  private func murakami(openLibrary: Bool = true, language: Bool = true) -> RoutingTransport {
    func work(_ id: String, _ label: String, wikis: Int, year: Int) -> String {
      entity(
        id, label: label,
        claims: item("P31", "Q571") + ","
          + #""P577":[{"mainsnak":{"datavalue":{"type":"time","value":{"time":"+\#(year)-01-01T00:00:00Z"}}}}]"#,
        sitelinks: wikis)
    }
    let entities = [
      entity(
        "Q134798", label: "Haruki Murakami",
        claims: (language ? item("P103", "Q5287") + "," : "")
          + #""P648":[{"mainsnak":{"datavalue":{"type":"string","value":"OL9A"}}}]"#),
      work("Q1", "Norwegian Wood", wikis: 40, year: 1987),
      work("Q2", "Uten Enten", wikis: 3, year: 2008),
      work("Q3", "Novelist as a Vocation", wikis: 3, year: 2015),
      entity("Q571", label: "book", claims: ""),
      entity(
        "Q5287", label: "Japanese",
        claims: #""P424":[{"mainsnak":{"datavalue":{"type":"string","value":"ja"}}}]"#),
    ]
    let docs = [
      doc("Norwegian Wood", editions: 60, year: 1987, author: "OL9A"),
      doc("Novelist as a Vocation", editions: 4, year: 2015, author: "OL9A"),
      doc("雨天炎天", editions: 1, year: 2008, language: "jpn", author: "OL9A"),
    ]
    let wikidata: [(String, Data)] = [
      (
        "list=search",
        Data(#"{"query":{"search":[{"title":"Q1"},{"title":"Q2"},{"title":"Q3"}]}}"#.utf8)
      ),
      ("wbgetentities", Data("{\"entities\":{\(entities.joined(separator: ","))}}".utf8)),
      ("itunes.apple.com", Data(#"{"results":[]}"#.utf8)),
    ]
    guard openLibrary else { return RoutingTransport(wikidata) }
    return RoutingTransport(
      wikidata + [
        ("openlibrary.org/authors/", Data(#"{"type":{"key":"/type/author"}}"#.utf8)),
        ("author_key", Data("{\"docs\":[\(docs.joined(separator: ","))]}".utf8)),
        ("openlibrary.org/search.json", Data(#"{"docs":[]}"#.utf8)),
      ])
  }

  @Test func aLittleKnownWorkNeedsAnEditionInTheReadersLanguage() async throws {
    let slots = try await WikidataWorks(transport: murakami(), languages: ["en"])
      .authorBooks("Q134798", name: "Haruki Murakami").slots

    #expect(slots.map(\.title) == ["Norwegian Wood", "Novelist as a Vocation"])
  }

  /// Open Library unreachable: nothing is dropped for lack of an edition, and the answer says
  /// it is incomplete (a refresh then keeps what it has and tries again later).
  @Test func withoutOpenLibraryNothingIsDroppedForLackOfAnEdition() async throws {
    let books = try await WikidataWorks(transport: murakami(openLibrary: false), languages: ["en"])
      .authorBooks("Q134798", name: "Haruki Murakami")

    #expect(books.slots.map(\.title) == ["Norwegian Wood", "Uten Enten", "Novelist as a Vocation"])
    #expect(!books.isComplete)
  }

  /// An author page Open Library no longer has (404) keeps its key, as before: the answer is
  /// complete, the books the same.
  @Test func aDeletedAuthorPageIsntASourceDown() async throws {
    let books = try await WikidataWorks(
      transport: FailingRoute(murakami(), failing: "openlibrary.org/authors/", status: 404),
      languages: ["en"]
    ).authorBooks("Q134798", name: "Haruki Murakami")

    #expect(books.slots.map(\.title) == ["Norwegian Wood", "Novelist as a Vocation"])
    #expect(books.isComplete)
  }

  /// A refresh while Open Library is down changes nothing and stays due: the next one, with
  /// every source answering, adds the books.
  @MainActor
  @Test func aRefreshWithASourceDownKeepsTheSlotsAndStaysDue() async throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Haruki Murakami", sourceID: "wikidata:Q134798",
        slots: [CollectionSlot(id: "wikidata:Q999999", title: "Kept book", mediaType: .book)]))
    clock.advance(by: 8 * 24 * 3600)

    await journal.refreshCollections(
      using: CollectionEngine(transport: murakami(openLibrary: false), languages: ["en"]))
    #expect(try journal.collection(id)?.slots.map(\.title) == ["Kept book"])

    await journal.refreshCollections(
      using: CollectionEngine(transport: murakami(), languages: ["en"]))
    #expect(
      try journal.collection(id)?.slots.map(\.title)
        == ["Kept book", "Norwegian Wood", "Novelist as a Vocation"])
  }

  @Test func anAuthorWithoutALanguageOnWikidataIsntTakenForAForeignOne() async throws {
    let slots = try await WikidataWorks(
      transport: murakami(openLibrary: true, language: false), languages: ["en"]
    ).authorBooks("Q134798", name: "Haruki Murakami").slots

    #expect(slots.map(\.title) == ["Norwegian Wood", "Uten Enten", "Novelist as a Vocation"])
  }
}

/// A route that answers with an HTTP error (a 404 for a deleted author page, Apple's 403 when it
/// throttles); every other request goes to `base`.
final class FailingRoute: HTTPTransport, @unchecked Sendable {
  private let base: HTTPTransport
  private let route: String
  private let status: Int

  init(_ base: HTTPTransport, failing route: String, status: Int) {
    self.base = base
    self.route = route
    self.status = status
  }

  func data(from url: URL) async throws -> Data {
    if url.absoluteString.contains(route) { throw HTTPError(statusCode: status) }
    return try await base.data(from: url)
  }
}
