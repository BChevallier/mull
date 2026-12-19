import Foundation
import Testing

@testable import JournalCore

/// The list shows up to 8 hits. In "All", at most 2 per medium (2 Dec 2026), so every medium the
/// text names stays in view; with one medium chosen, up to 4 of it.
@Suite struct OneMediumFillsTheListTests {
  private func series(_ name: String) -> Candidate {
    Candidate(
      title: name, creator: nil, mediaType: .series, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "tvmaze:\(name)")
  }

  private func podcastShow(_ name: String) -> Candidate {
    Candidate(
      title: name, creator: "Host", mediaType: .podcastEpisode, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "itunes-show:\(name)", isPodcastShow: true)
  }

  @Test func theSeriesChipShowsUpToFourSeries() async {
    let names = (1...10).map { "The Office \($0)" }
    let lookup = Lookup(sources: [FixedSource(result: .success(names.map(series)))])

    let hits = await lookup.search("the office", medium: .series).candidates

    #expect(hits.count == 4)
  }

  @Test func thePodcastsChipShowsMoreThanTwoShows() async {
    let names = (1...4).map { "Hardcore History \($0)" }
    let lookup = Lookup(sources: [FixedSource(result: .success(names.map(podcastShow)))])

    let hits = await lookup.search("hardcore history", medium: .podcastEpisode).candidates

    #expect(hits.count == 4)
  }

  @Test func allShowsAtMostTwoOfEachMedium() async {
    let books = (1...3).map {
      Candidate(
        title: "The Office \($0)", creator: "Author", mediaType: .book, year: nil, coverURL: nil,
        sourceURL: nil, externalID: "openlibrary:\($0)")
    }
    let episode = Candidate(
      title: "The Office", creator: "Office Hours", mediaType: .podcastEpisode, year: nil,
      coverURL: nil, sourceURL: nil, externalID: "itunes:ep")
    let lookup = Lookup(sources: [
      FixedSource(result: .success((1...3).map { series("The Office \($0)") })),
      FixedSource(result: .success(books)),
      // A show and its episodes are one medium: podcasts.
      FixedSource(
        result: .success((1...2).map { podcastShow("The Office \($0)") } + [episode])),
    ])

    let hits = await lookup.search("the office").candidates

    #expect(hits.filter { $0.mediaType == .series }.count == 2)
    #expect(hits.filter { $0.mediaType == .book }.count == 2)
    #expect(hits.filter { $0.mediaType == .podcastEpisode }.count == 2)
  }
}
