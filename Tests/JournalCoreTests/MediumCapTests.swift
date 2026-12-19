import Foundation
import Testing

@testable import JournalCore

/// Other media stay in view (by the cap of two per medium): two book
/// sources can't fill the list with books, four films can't hide the book.
@Suite struct MediumCapTests {
  private static let authors = [
    "ol1": "Margaret Cheney", "ol2": "Nikola Tesla", "ol3": "Walter Isaacson",
    "ab1": "Sean Patrick", "ab2": "Bernard Carlson", "ab3": "Richard Munson",
  ]

  private func hit(_ title: String, _ type: MediaType, _ id: String) -> Candidate {
    Candidate(
      title: title, creator: Self.authors[id, default: "Someone"], mediaType: type, year: nil,
      coverURL: nil,
      sourceURL: nil, externalID: "\(type.rawValue):\(id)")
  }

  @Test func twoBookSourcesDontCrowdOutOtherMedia() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success((1...3).map { hit("Tesla", .book, "ol\($0)") })),
      FixedSource(result: .success((1...3).map { hit("Tesla", .book, "ab\($0)") })),
      FixedSource(result: .success((1...3).map { hit("Tesla", .film, "f\($0)") })),
    ])

    let types = await lookup.search("tesla").candidates.map(\.mediaType)

    #expect(types.filter { $0 == .book }.count == 2)
    #expect(types.filter { $0 == .film }.count == 2)
  }

  @Test func fourFilmsDontHideTheBook() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success((1...5).map { hit("Crime and Punishment", .film, "f\($0)") })),
      FixedSource(result: .success([hit("Crime and Punishment", .book, "b1")])),
    ])

    let shown = await lookup.search("crime and punishment").candidates
      .prefix(Lookup.visibleHits)

    #expect(shown.map(\.mediaType).prefix(3) == [.film, .book, .film])
  }

  @Test func aCloserHitStillComesFirstWhateverItsMedium() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([hit("Dune Messiah", .book, "b1")])),
      FixedSource(result: .success([hit("Dune", .film, "f1"), hit("Dune", .film, "f2")])),
    ])

    let types = await lookup.search("dune").candidates.map(\.mediaType)

    #expect(types == [.film, .film, .book])
  }
}

/// Typing a title with its creator ("schachnovelle zweig", "acquired tesla") is as close as
/// typing the title alone: the hit whose title and creator hold every typed word comes first.
@Suite struct TitleAndCreatorTests {
  private func hit(_ title: String, by creator: String?, _ type: MediaType) -> Candidate {
    Candidate(
      title: title, creator: creator, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "\(type.rawValue):\(title):\(creator ?? "")")
  }

  @Test func titleAndCreatorTypedTogetherComeFirst() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("Tesla", by: "W. Bernard Carlson", .book),
          hit("Acquired: The Tesla Story", by: "Someone", .book),
        ])),
      FixedSource(result: .success([hit("Tesla", by: "Acquired", .podcastEpisode)])),
    ])

    let first = await lookup.search("acquired tesla").candidates.first

    #expect(first?.creator == "Acquired")
  }

  @Test func theTitleMustStillBeTyped() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("Chess Story", by: "Stefan Zweig", .book),
          hit("Schachnovelle", by: "Stefan Zweig", .book),
        ]))
    ])

    let first = await lookup.search("schachnovelle zweig").candidates.first

    #expect(first?.title == "Schachnovelle")
  }
}
