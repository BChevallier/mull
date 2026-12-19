import Foundation
import Testing

@testable import JournalCore

/// Narrowing a search to one medium: only its sources are asked, only its hits
/// come back; links resolve whatever the medium.
@Suite struct MediumFilterTests {
  /// Counts how often it was asked, and answers with one hit of its medium.
  final class CountingSource: MetadataSource, @unchecked Sendable {
    let medium: MediaType
    private let lock = NSLock()
    private var count = 0
    var asked: Int { lock.withLock { count } }
    var media: Set<MediaType> { [medium] }

    init(_ medium: MediaType) { self.medium = medium }

    func search(_ text: String) async throws -> [Candidate] {
      lock.withLock { count += 1 }
      return [
        Candidate(
          title: text, creator: nil, mediaType: medium, year: nil, coverURL: nil,
          sourceURL: nil, externalID: "\(medium.rawValue):1")
      ]
    }
  }

  @Test func narrowingAsksOnlyThatMediumsSourcesAndShowsOnlyItsHits() async {
    let books = CountingSource(.book)
    let films = CountingSource(.film)
    let lookup = Lookup(sources: [books, films])

    let hits = await lookup.search("dune", medium: .book).candidates

    #expect(hits.map(\.mediaType) == [.book])
    #expect(books.asked == 1)
    #expect(films.asked == 0)
  }

  @Test func withoutAMediumEverySourceIsAsked() async {
    let books = CountingSource(.book)
    let films = CountingSource(.film)

    let hits = await Lookup(sources: [books, films]).search("dune").candidates

    #expect(Set(hits.map(\.mediaType)) == [.book, .film])
  }

  @Test func everySourceSaysWhatItFinds() {
    let media = Lookup.sources.map(\.media)
    #expect(media == [[.book], [.book], [.podcastEpisode], [.film], [.series]])
  }
}
