import Foundation
import Testing

@testable import JournalCore

/// A podcast's full episode list from its RSS feed, with Apple's list as the fallback.
@MainActor
@Suite struct PodcastFeedTests {
  private let feedURL = URL(string: "https://feed.podbean.com/voraces/feed.xml")!

  private var show: Candidate {
    Candidate(
      title: "Harry Potter and The Methods of Rationality Audiobook",
      creator: "Harry Potter and The Methods of Rationality Audiobook",
      mediaType: .podcastEpisode, year: 2019, coverURL: nil, sourceURL: nil,
      externalID: "itunes-show:1465181848", isPodcastShow: true, episodeCount: 137,
      feedURL: feedURL)
  }

  private func source(feed: String?, apple: Bool) throws -> ITunesPodcastSource {
    var routes: [(String, Data)] = []
    if let feed { routes.append(("feed.podbean.com", try fixture(feed, extension: "xml"))) }
    if apple {
      routes.append(("itunes.apple.com/lookup", try fixture("itunes-lookup-hpmor-episodes")))
    }
    return ITunesPodcastSource(transport: RoutingTransport(routes))
  }

  @Test func theFeedListsEveryEpisodeOldestFirst() async throws {
    let list = try await source(feed: "rss-hpmor-audiobook", apple: false).episodes(of: show)

    #expect(list.episodes.count == 137)
    #expect(list.isComplete)
    let first = try #require(list.episodes.first)
    #expect(first.title == "Chapter 1: A Day of Very Low Probability")
    #expect(first.guid == "voraces.podbean.com/d6d93ecf-057b-30b1-b61b-1248f6f36a73")
    #expect(first.durationMinutes == 24)  // 1418 s
    #expect(first.url?.host() == "voraces.podbean.com")
    #expect(list.episodes[1].title.hasPrefix("Chapter 2"))
    let hours = Double(list.episodes.compactMap(\.durationMinutes).reduce(0, +)) / 60
    #expect(abs(hours - 93.2) < 0.5)
  }

  @Test func whenTheFeedFailsAppleListsThem() async throws {
    let list = try await source(feed: nil, apple: true).episodes(of: show)

    #expect(list.episodes.count == 137)
    #expect(list.episodes.first?.title == "Chapter 1: A Day of Very Low Probability")
  }

  @Test func aTrimmedFeedGivesWayToALongerAppleList() async throws {
    let list = try await source(feed: "rss-hpmor-trimmed", apple: true).episodes(of: show)

    #expect(list.episodes.count == 137)
  }

  @Test func aTrimmedFeedAloneSaysItIsIncomplete() async throws {
    let list = try await source(feed: "rss-hpmor-trimmed", apple: false).episodes(of: show)

    #expect(list.episodes.count == 3)
    #expect(list.totalCount == 137)
    #expect(!list.isComplete)
  }

  private let showArtwork = URL(
    string: "https://pbcdn1.podbean.com/imglogo/image-logo/4927577/HPMOR_carrot_small7x1jk.jpg")!

  /// Covers come from the publisher's feed: an episode's own artwork, else the show's.
  @Test func episodesShowTheFeedsArtwork() async throws {
    let list = try await source(feed: "rss-hpmor-audiobook", apple: false).episodes(of: show)

    #expect(list.artworkURL == showArtwork)
    #expect(list.episodes.first?.artworkURL == showArtwork)
    let own = list.episodes.compactMap(\.artworkURL).filter { $0 != showArtwork }
    #expect(own.count == 4)
    #expect(own.allSatisfy { $0.absoluteString.contains("/ep-logo/") })
  }

  /// Apple's list, taken because the feed lists fewer: each episode still shows the feed's
  /// artwork, not Apple's.
  @Test func appleListedEpisodesShowTheFeedsArtworkWhenTheFeedWasRead() async throws {
    let list = try await source(feed: "rss-hpmor-trimmed", apple: true).episodes(of: show)

    #expect(list.episodes.count == 137)
    #expect(list.artworkURL == showArtwork)
    #expect(list.episodes.allSatisfy { $0.artworkURL == showArtwork })
  }

  /// No feed to read: Apple's artwork is all there is.
  @Test func withoutTheFeedEpisodesKeepApplesArtwork() async throws {
    let list = try await source(feed: nil, apple: true).episodes(of: show)

    #expect(list.artworkURL == nil)
    #expect(list.episodes.first?.artworkURL?.host() == "is1-ssl.mzstatic.com")
  }

  @Test func durationsAreReadInEveryCommonForm() throws {
    let xml = """
      <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
      <item><title>A</title><guid>a</guid><pubDate>Mon, 01 Jan 2024 10:00:00 +0000</pubDate>
      <itunes:duration>1:02:03</itunes:duration></item>
      <item><title>B</title><guid>b</guid><pubDate>Tue, 02 Jan 2024 10:00:00 GMT</pubDate>
      <itunes:duration>45:30</itunes:duration></item>
      <item><title>C</title><guid>c</guid><pubDate>Wed, 03 Jan 2024 10:00:00 +0000</pubDate>
      </item>
      </channel></rss>
      """

    let episodes = try #require(PodcastFeed.episodes(from: Data(xml.utf8)))

    #expect(episodes.map(\.durationMinutes) == [62, 46, nil])
    #expect(episodes.map(\.title) == ["A", "B", "C"])
  }

  /// A feed's duration is anyone's text: nonsense or an absurd length is no length, not a crash.
  @Test(arguments: [
    "inf", "-inf", "nan", "1e30", "12345678901234567890123", "1:12345678901234567890123",
    "10000000", "-60", "",
  ])
  func anImpossibleDurationIsLeftOut(text: String) {
    #expect(PodcastFeed.minutes(text) == nil)
  }

  @Test func aNewestFirstFeedIsTurnedAround() throws {
    let xml = """
      <rss><channel>
      <item><title>New</title><guid>n</guid><pubDate>Tue, 02 Jan 2024 10:00:00 +0000</pubDate></item>
      <item><title>Old</title><guid>o</guid><pubDate>Mon, 01 Jan 2024 10:00:00 +0000</pubDate></item>
      </channel></rss>
      """

    #expect(try PodcastFeed.episodes(from: Data(xml.utf8))?.map(\.title) == ["Old", "New"])
  }

  /// The feed's own season and episode number, a bonus episode, and each episode's artwork when
  /// it has one.
  @Test func anEpisodeKeepsItsNumberBonusAndArtwork() throws {
    let xml = """
      <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
      <item><title>Tesla</title><guid>t</guid><itunes:episode>212</itunes:episode>
        <itunes:season>3</itunes:season><itunes:image href="https://example.com/tesla.jpg"/></item>
      <item><title>Q&amp;A</title><guid>q</guid><itunes:episodeType>bonus</itunes:episodeType></item>
      </channel></rss>
      """

    let episodes = try #require(PodcastFeed.episodes(from: Data(xml.utf8)))

    #expect(episodes.map(\.number) == [212, nil])
    #expect(episodes.map(\.season) == [3, nil])
    #expect(episodes.map(\.isBonus) == [false, true])
    #expect(episodes.first?.artworkURL == URL(string: "https://example.com/tesla.jpg"))
    #expect(episodes.last?.artworkURL == nil)
  }

  /// The show's own artwork: the channel's `itunes:image`, an item's not taken for it.
  @Test func theChannelsArtworkIsRead() throws {
    let xml = """
      <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
      <image><url>https://example.com/rss-image.jpg</url></image>
      <itunes:image href="https://example.com/show.jpg"/>
      <item><title>A</title><guid>a</guid><itunes:image href="https://example.com/a.jpg"/></item>
      </channel></rss>
      """

    let feed = try #require(PodcastFeed.read(Data(xml.utf8)))

    #expect(feed.artworkURL == URL(string: "https://example.com/show.jpg"))
    #expect(feed.episodes.first?.artworkURL == URL(string: "https://example.com/a.jpg"))
  }

  /// Without `itunes:image`, the plain RSS `<image>`; an item's image before the channel's
  /// isn't the show's.
  @Test func withoutItunesArtworkTheRSSImageIsTheShows() throws {
    let xml = """
      <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
      <item><title>A</title><guid>a</guid><itunes:image href="https://example.com/a.jpg"/></item>
      <image><url>https://example.com/rss-image.jpg</url><title>Show</title></image>
      </channel></rss>
      """

    let feed = try #require(PodcastFeed.read(Data(xml.utf8)))

    #expect(feed.artworkURL == URL(string: "https://example.com/rss-image.jpg"))
  }

  @Test func aFeedWithoutArtworkHasNone() throws {
    let xml = "<rss><channel><item><title>A</title></item></channel></rss>"

    #expect(try #require(PodcastFeed.read(Data(xml.utf8))).artworkURL == nil)
  }

  /// A feed is anyone's text: an image that isn't on the web (a file on this device) is none.
  @Test func artworkOffTheWebIsLeftOut() throws {
    let xml = """
      <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>
      <itunes:image href="file:///etc/passwd"/>
      <item><title>A</title><itunes:image href="javascript:alert(1)"/></item>
      </channel></rss>
      """

    let feed = try #require(PodcastFeed.read(Data(xml.utf8)))

    #expect(feed.artworkURL == nil)
    #expect(feed.episodes.first?.artworkURL == nil)
  }

  @Test func listsAreKeptForADay() {
    let clock = FakeClock()
    let cache = PodcastEpisodeCache(now: { clock.now })
    let list = PodcastShowEpisodes(episodes: [], totalCount: 0)

    cache["itunes-show:1"] = list
    clock.advance(by: 23 * 3600)
    #expect(cache["itunes-show:1"] == list)
    clock.advance(by: 2 * 3600)
    #expect(cache["itunes-show:1"] == nil)
  }
}

/// Next for a podcast: the episode after the newest one logged, by the feed's order.
@MainActor
@Suite struct PodcastNextEpisodeTests {
  private let show = Candidate(
    title: "HPMOR", creator: "HPMOR", mediaType: .podcastEpisode, year: nil, coverURL: nil,
    sourceURL: nil, externalID: "itunes-show:1", isPodcastShow: true, episodeCount: 6)

  private let episodes = (1...6).map {
    PodcastEpisode(
      guid: "g\($0)", title: "Chapter \($0)", published: Date(timeIntervalSince1970: Double($0)),
      durationMinutes: 20, url: nil, externalID: nil)
  }

  @Test func aShowNotStartedBeginsAtTheFirstEpisode() throws {
    let journal = try makeJournal()

    #expect(try journal.nextPodcastEpisode(of: show.title, in: episodes)?.title == "Chapter 1")
  }

  @Test func itFollowsTheFurthestEpisodeNotTheLastLogged() throws {
    let journal = try makeJournal()
    try journal.logPodcastEpisode(episodes[4], of: show)
    try journal.logPodcastEpisode(episodes[1], of: show)

    #expect(try journal.nextPodcastEpisode(of: show.title, in: episodes)?.title == "Chapter 6")
  }

  @Test func anEpisodeLoggedFromSearchMatchesByTitle() throws {
    let journal = try makeJournal()
    _ = try journal.logItem(
      Candidate(
        title: "Chapter 3", creator: "HPMOR", mediaType: .podcastEpisode, year: nil,
        coverURL: nil, sourceURL: nil, externalID: "itunes:99"))

    #expect(try journal.nextPodcastEpisode(of: show.title, in: episodes)?.title == "Chapter 4")
  }

  @Test func thereIsNoNextAfterTheLastEpisode() throws {
    let journal = try makeJournal()
    try journal.logPodcastEpisode(episodes[5], of: show)

    #expect(try journal.nextPodcastEpisode(of: show.title, in: episodes) == nil)
  }

  @Test func anotherShowsEpisodesDontCount() throws {
    let journal = try makeJournal()
    let other = Candidate(
      title: "Other", creator: "Other", mediaType: .podcastEpisode, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "itunes-show:2", isPodcastShow: true)
    try journal.logPodcastEpisode(episodes[2], of: other)

    #expect(try journal.nextPodcastEpisode(of: show.title, in: episodes)?.title == "Chapter 1")
  }
}

/// Trailers aren't episodes (collections, 2 Dec 2026): a show's count and slots leave them out.
@Suite struct PodcastFeedTrailerTests {
  @Test func trailersAreLeftOut() throws {
    let feed = """
      <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel><title>Show</title>
      <item><title>Coming soon</title><itunes:episodeType>trailer</itunes:episodeType>
      <pubDate>Mon, 01 Jan 2024 08:00:00 +0000</pubDate></item>
      <item><title>Episode 1</title><itunes:episodeType>full</itunes:episodeType>
      <pubDate>Mon, 08 Jan 2024 08:00:00 +0000</pubDate></item>
      <item><title>Bonus: Q&amp;A</title><itunes:episodeType>bonus</itunes:episodeType>
      <pubDate>Mon, 15 Jan 2024 08:00:00 +0000</pubDate></item>
      </channel></rss>
      """

    let episodes = try #require(PodcastFeed.episodes(from: Data(feed.utf8)))

    #expect(episodes.map(\.title) == ["Episode 1", "Bonus: Q&A"])
  }

  /// Apple counts the trailer among a show's episodes (Acquired: 218 with its trailer): a feed
  /// listing all of them is still the whole show, so its episodes can be counted.
  @Test func aFeedIsCompleteWhenItListsWhatAppleCountsTrailerIncluded() async throws {
    let feed = """
      <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel><title>Show</title>
      <item><title>Trailer</title><itunes:episodeType>trailer</itunes:episodeType></item>
      <item><title>One</title><pubDate>Mon, 08 Jan 2024 08:00:00 +0000</pubDate></item>
      <item><title>Two</title><pubDate>Mon, 15 Jan 2024 08:00:00 +0000</pubDate></item>
      </channel></rss>
      """
    let show = Candidate(
      title: "Show", creator: "Show", mediaType: .podcastEpisode, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "itunes-show:1", isPodcastShow: true, episodeCount: 3,
      feedURL: URL(string: "https://example.com/feed.xml"))
    let source = ITunesPodcastSource(
      transport: RoutingTransport([("example.com/feed.xml", Data(feed.utf8))]))

    let list = try await source.episodes(of: show)

    #expect(list.episodes.map(\.title) == ["One", "Two"])
    #expect(list.isComplete)
  }
}
