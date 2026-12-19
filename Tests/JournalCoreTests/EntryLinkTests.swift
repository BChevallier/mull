import Foundation
import Testing

@testable import JournalCore

/// Articles, videos and episodes link back to the thing itself.
@MainActor
@Suite struct EntryLinkTests {
  private func candidate(_ type: MediaType, url: String?) -> Candidate {
    Candidate(
      title: "Thing", creator: "Someone", mediaType: type, year: nil, coverURL: nil,
      sourceURL: url.flatMap(URL.init(string:)), externalID: nil)
  }

  @Test func articlesVideosAndPodcastEpisodesShowTheirLink() throws {
    let journal = try makeJournal()
    for type in [MediaType.article, .video, .podcastEpisode] {
      let item = try journal.logItem(candidate(type, url: "https://example.com/\(type.rawValue)"))
      #expect(item.link?.absoluteString == "https://example.com/\(type.rawValue)")
      #expect(item.showsLink, "\(type)")
    }
  }

  @Test func aSeriesEpisodeLinksToItsPage() throws {
    let journal = try makeJournal()
    let show = Candidate(
      title: "Severance", creator: "Severance", mediaType: .series, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "tvmaze:1")
    let episode = try journal.logEpisode(
      TVEpisode(
        id: 1, place: EpisodePlace(season: 1, episode: 1), name: "Pilot", runtimeMinutes: 50,
        url: URL(string: "https://www.tvmaze.com/episodes/1")),
      of: show)

    #expect(episode.showsLink)
    #expect(episode.link?.host() == "www.tvmaze.com")
  }

  @Test func aTVmazeEpisodeLinksToTVmazeOnceThroughItsCredit() throws {
    let journal = try makeJournal()
    let show = Candidate(
      title: "Severance", creator: "Severance", mediaType: .series, year: nil,
      coverURL: URL(string: "https://static.tvmaze.com/uploads/images/a.jpg"),
      sourceURL: URL(string: "https://www.tvmaze.com/shows/1/severance"), externalID: "tvmaze:1")
    let episode = try journal.logEpisode(
      TVEpisode(
        id: 1, place: EpisodePlace(season: 1, episode: 1), name: "Pilot", runtimeMinutes: 50,
        url: URL(string: "https://www.tvmaze.com/episodes/1")),
      of: show)

    #expect(episode.coverCredit?.url?.absoluteString == "https://www.tvmaze.com/episodes/1")
    #expect(!episode.showsLink)  // "View on TVmaze" already goes to the episode
  }

  @Test func booksAndFilmsDont() throws {
    let journal = try makeJournal()

    #expect(!(try journal.logItem(candidate(.book, url: "https://openlibrary.org/x"))).showsLink)
    #expect(!(try journal.logItem(candidate(.film, url: "https://wikidata.org/x"))).showsLink)
  }

  @Test func noLinkNoLine() throws {
    let journal = try makeJournal()

    #expect(!(try journal.logItem(candidate(.article, url: nil))).showsLink)
  }
}
