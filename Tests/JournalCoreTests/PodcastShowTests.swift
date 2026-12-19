import Foundation
import Testing

@testable import JournalCore

/// Podcasts themselves in search, their episode lists, and logging from the show sheet.
@MainActor
@Suite struct PodcastShowTests {
  private func hpmor() async throws -> Candidate {
    let source = ITunesPodcastSource(
      transport: FakeTransport(try fixture("itunes-shows-methods-of-rationality")))
    return try #require(try await source.search("methods of rationality").first)
  }

  @Test func searchFindsThePodcastItself() async throws {
    let show = try await hpmor()

    #expect(show.title == "Harry Potter and The Methods of Rationality Audiobook")
    #expect(show.creator == show.title)  // People groups a podcast's entries by its name
    #expect(show.mediaType == .podcastEpisode)
    #expect(show.isPodcastShow)
    #expect(show.isShow)
    #expect(show.episodeCount == 137)
    #expect(show.byline == "Jack Voraces")
    #expect(show.feedURL?.absoluteString == "https://feed.podbean.com/voraces/feed.xml")
    #expect(show.externalID == "itunes-show:1465181848")
    #expect(show.coverURL?.absoluteString.hasSuffix("600x600bb.jpg") == true)
    #expect(show.sourceURL?.host() == "podcasts.apple.com")
  }

  @Test func showsComeBeforeEpisodes() async throws {
    let source = ITunesPodcastSource(
      transport: RoutingTransport([
        ("entity=podcastEpisode", try fixture("itunes-episodes-methods-of-rationality")),
        ("entity=podcast&", try fixture("itunes-shows-methods-of-rationality")),
      ]))

    let hits = try await source.search("methods of rationality")

    #expect(hits.prefix(3).map(\.isPodcastShow) == [true, true, true])
    #expect(hits.count > 3)
    let episode = try #require(hits.last)
    #expect(!episode.isPodcastShow)
    #expect(episode.episodeCount == nil)
  }

  @Test func aFailedShowSearchStillGivesEpisodes() async throws {
    let source = ITunesPodcastSource(
      transport: RoutingTransport([
        ("entity=podcastEpisode", try fixture("itunes-episodes-methods-of-rationality"))
      ]))

    let hits = try await source.search("methods of rationality")

    #expect(!hits.isEmpty)
    #expect(hits.allSatisfy { !$0.isPodcastShow })
  }

  @Test func aShowsEpisodesComeFromAppleOldestFirst() async throws {
    let source = ITunesPodcastSource(
      transport: FakeTransport(try fixture("itunes-lookup-hpmor-episodes")))

    let list = try await source.episodes(of: try await hpmor())

    #expect(list.episodes.count == 137)
    #expect(list.totalCount == 137)
    let first = try #require(list.episodes.first)
    #expect(first.title == "Chapter 1: A Day of Very Low Probability")
    #expect(first.durationMinutes == 24)
    #expect(first.guid == "voraces.podbean.com/d6d93ecf-057b-30b1-b61b-1248f6f36a73")
    #expect(first.url?.host() == "podcasts.apple.com")
    let dates = list.episodes.compactMap(\.published)
    #expect(dates.count == 137)
    #expect(dates == dates.sorted())
  }

  @Test func loggingAnEpisodeFromTheSheetFilesItUnderTheShow() async throws {
    let journal = try makeJournal()
    let show = try await hpmor()
    let episode = PodcastEpisode(
      guid: "g1", title: "Chapter 1", published: Date(timeIntervalSince1970: 0),
      durationMinutes: 24, url: URL(string: "https://podcasts.apple.com/e/1"),
      externalID: "itunes:1")

    let item = try journal.logPodcastEpisode(episode, of: show)

    #expect(item.title == "Chapter 1")
    #expect(item.mediaType == .podcastEpisode)
    #expect(item.creator == show.title)
    #expect(item.durationMinutes == 24)
    #expect(item.coverURL == show.coverURL)
  }

  /// A whole podcast isn't an entry: one of its episodes is, or the podcast is collected.
  @Test func aPodcastShowHitIsNotLoggedAsAnEntry() async throws {
    let journal = try makeJournal()
    let show = try await hpmor()

    #expect(throws: JournalError.wholeShow) { try journal.logItem(show) }
    #expect(try journal.items().isEmpty)
  }
}

/// Show hits (podcasts and series) come before other hits that match as closely.
@Suite struct ShowHitOrderTests {
  private func podcastShow(_ title: String) -> Candidate {
    Candidate(
      title: title, creator: title, mediaType: .podcastEpisode, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "itunes-show:\(title)", isPodcastShow: true, episodeCount: 10)
  }
  private func series(_ title: String) -> Candidate {
    Candidate(
      title: title, creator: title, mediaType: .series, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "tvmaze:\(title)")
  }
  private func episode(_ title: String) -> Candidate {
    Candidate(
      title: title, creator: "Some show", mediaType: .podcastEpisode, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "itunes:\(title)")
  }

  @Test func showsLeadAtTheSameClosenessAndAreCapped() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([episode("Rationality"), episode("Rationality chapter 1")])),
      FixedSource(
        result: .success([
          podcastShow("Rationality"), podcastShow("Rationality Podcast"),
          podcastShow("Rationality Again"),
        ])),
      FixedSource(result: .success([series("Rationality"), series("Rationality: The Series")])),
    ])

    let titles = await lookup.search("rationality").candidates.map {
      "\($0.isShow ? "show" : "ep") \($0.title)"
    }

    // Two podcasts (a show and an episode count alike) and two series; a show before its
    // episode.
    #expect(
      Set(titles) == [
        "show Rationality", "ep Rationality", "show Rationality: The Series",
      ])
    #expect(titles.count == 4)
    #expect(titles.firstIndex(of: "show Rationality")! < titles.firstIndex(of: "ep Rationality")!)
  }

  @Test func aCloserNonShowStillComesFirst() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([podcastShow("Dune Pod")])),
      FixedSource(result: .success([episode("Dune")])),
    ])

    let titles = await lookup.search("dune").candidates.map(\.title)

    #expect(titles == ["Dune", "Dune Pod"])
  }
}
