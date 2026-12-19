import Foundation
import Testing

@testable import JournalCore

/// Results show as sources answer (1 Dec 2026: Open Library takes 3–16 s and search waited for
/// it): a slow source never holds back the others' hits.
@Suite struct SearchAsItArrivesTests {
  /// Answers only after a long wait (or when the search is dropped).
  private struct SlowSource: MetadataSource {
    func search(_ text: String) async throws -> [Candidate] {
      try await Task.sleep(for: .seconds(60))
      return []
    }
  }

  private func hit(_ title: String, _ type: MediaType) -> Candidate {
    Candidate(
      title: title, creator: nil, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "\(type.rawValue):\(title)")
  }

  @Test func aFastSourcesHitsShowWhileASlowOneIsStillOut() async {
    let lookup = Lookup(sources: [
      SlowSource(), FixedSource(result: .success([hit("Dune", .film)])),
    ])

    var first: LookupResult?
    for await result in lookup.searchAsItArrives("dune") {
      first = result
      break
    }

    #expect(first?.candidates.map(\.title) == ["Dune"])
    #expect(first?.isComplete == false)
  }

  @Test func theLastResultHasEverySourceRankedTogether() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([hit("Dune", .podcastEpisode)])),
      FixedSource(result: .success([hit("Dune", .book)])),
    ])

    var results: [LookupResult] = []
    for await result in lookup.searchAsItArrives("dune") { results.append(result) }

    #expect(results.last?.candidates.map(\.mediaType) == [.book, .podcastEpisode])
    #expect(results.last?.isComplete == true)
    #expect(results.dropLast().allSatisfy { !$0.isComplete })
  }

  @Test func aFailedSourceIsOnlyReportedOnceItHasFailed() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .failure(Offline()))
    ])

    var results: [LookupResult] = []
    for await result in lookup.searchAsItArrives("dune") { results.append(result) }

    #expect(results.last?.someSourcesFailed == true)
    #expect(results.last?.isComplete == true)
  }
}
