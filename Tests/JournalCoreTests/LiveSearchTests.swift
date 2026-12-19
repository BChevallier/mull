import Foundation
import Testing

@testable import JournalCore

/// Real searches against the real services (Open Library, Apple, Wikidata, TVmaze), so the
/// lookups are checked the way people use them, not only against recorded answers. Runs only
/// from `scripts/live-search.sh` (env `MULL_LIVE`), never in check.sh: the network changes.
/// Each query must show its expected hit among the hits the search box shows.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MULL_LIVE"] == "1"))
struct LiveSearchTests {
  static let cases: [(query: String, type: MediaType, title: String)] = [
    ("schachnovelle zweig", .book, "Schachnovelle"),
    ("crime and punishment", .book, "Crime and Punishment"),
    ("acquired tesla", .podcastEpisode, "Tesla"),
    ("a few good men", .film, "A Few Good Men"),
    ("12 angry men", .film, "12 Angry Men"),
    ("breaking bad", .series, "Breaking Bad"),
    ("doctor who", .series, "Doctor Who"),
    ("shadow & bone", .series, "Shadow and Bone"),
    (
      "methods of rationality", .podcastEpisode,
      "Harry Potter and The Methods of Rationality Audiobook"
    ),
  ]

  @Test(arguments: cases.map(\.query))
  func theExpectedHitIsShown(query: String) async throws {
    let expected = try #require(Self.cases.first { $0.query == query })
    let result = await Lookup(sources: Lookup.sources).search(query)
    let shown = result.candidates.prefix(Lookup.visibleHits)
    for (index, hit) in shown.enumerated() {
      print("LIVE \(query) | \(index + 1) \(hit.mediaType) | \(hit.title) | \(hit.byline ?? "-")")
    }
    if result.someSourcesFailed { print("LIVE \(query) | a source failed") }
    #expect(
      shown.contains { $0.mediaType == expected.type && $0.title == expected.title },
      "\(query): \(expected.title) (\(expected.type)) not among the \(Lookup.visibleHits) shown")
  }
}
