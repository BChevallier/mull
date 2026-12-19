import Foundation
import Testing

@testable import JournalCore

/// Books, films, series and videos come before podcasts when both really match what was typed
/// (1 Dec 2026: "I don't want podcasts cluttering my search field"). A podcast still leads
/// when nothing else matches for real.
@Suite struct WorksBeforePodcastsTests {
  private func hit(_ title: String, _ type: MediaType, by creator: String? = nil) -> Candidate {
    Candidate(
      title: title, creator: creator, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "\(type.rawValue):\(title)")
  }

  private func show(_ name: String) -> Candidate {
    Candidate(
      title: name, creator: "Host", mediaType: .podcastEpisode, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "itunes-show:\(name)")
  }

  @Test func anEqualMatchPutsTheBookAndFilmBeforeThePodcasts() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([show("Sapiens"), hit("Sapiens", .podcastEpisode)])),
      FixedSource(result: .success([hit("Sapiens", .book, by: "Yuval Noah Harari")])),
      FixedSource(result: .success([hit("Sapiens", .film)])),
    ])

    let types = await lookup.search("sapiens").candidates.map(\.mediaType)

    #expect(types.prefix(2) == [.book, .film])
    #expect(types.suffix(2) == [.podcastEpisode, .podcastEpisode])
  }

  @Test func anExactPodcastEpisodeStillGoesAfterAFilmContainingTheWords() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([hit("Sunrise on the Reaping", .podcastEpisode)])),
      FixedSource(result: .success([hit("The Hunger Games: Sunrise on the Reaping", .film)])),
    ])

    let titles = await lookup.search("sunrise on the reaping").candidates.map(\.title)

    #expect(titles == ["The Hunger Games: Sunrise on the Reaping", "Sunrise on the Reaping"])
  }

  @Test func aPodcastLeadsWhenNothingElseReallyMatches() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([hit("Tesla Motors", .book)])),
      FixedSource(result: .success([hit("Tesla", .podcastEpisode, by: "Acquired")])),
    ])

    let titles = await lookup.search("acquired tesla").candidates.map(\.title)

    #expect(titles.first == "Tesla")
  }
}
