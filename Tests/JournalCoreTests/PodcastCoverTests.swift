import Foundation
import Testing

@testable import JournalCore

/// A podcast episode shows the publisher's artwork from the show's feed; Apple's only when the
/// feed has none. Apple allows its artwork only next to a link to its store; the feed's needs no
/// store credit.
@MainActor
@Suite struct PodcastCoverTests {
  private let apple = URL(string: "https://is1-ssl.mzstatic.com/image/thumb/acquired.jpg")!
  private let feedArt = URL(string: "https://images.example-host.fm/acquired.jpg")!
  private let showPage = URL(string: "https://podcasts.apple.com/podcast/id1050462261")!

  private var show: Candidate {
    Candidate(
      title: "Acquired", creator: "Ben Gilbert and David Rosenthal", mediaType: .podcastEpisode,
      year: nil, coverURL: apple, sourceURL: showPage,
      externalID: SourceID.itunesShow.id(1_050_462_261), isPodcastShow: true)
  }

  @Test func anEpisodePickedInTheShowsSheetShowsTheFeedsArtwork() throws {
    let journal = try makeJournal()
    let episode = PodcastEpisode(
      guid: "tesla", title: "Tesla", published: nil, durationMinutes: 180,
      url: URL(string: "https://www.acquired.fm/episodes/tesla"), externalID: nil,
      artworkURL: feedArt)

    let entry = try journal.logPodcastEpisode(episode, of: show)

    #expect(entry.coverURL == feedArt)
    #expect(entry.coverCredit == nil)
    let record = try journal.itemRecord(entry.id)
    #expect(!record.needsStorePageForCover)
    #expect(record.coverPageURLString != showPage.absoluteString)
  }

  @Test func anEpisodeLoggedFromAPodcastsWallShowsItsSlotsFeedArtwork() throws {
    let journal = try makeJournal()
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: SourceID.itunesShow.id(1_050_462_261),
        slots: [
          CollectionSlot(
            id: "guid:tesla", title: "Tesla", mediaType: .podcastEpisode,
            url: URL(string: "https://www.acquired.fm/episodes/tesla"), coverURL: feedArt)
        ], coverURL: feedArt))
    let wall = try #require(try journal.collection(id))
    let slot = try #require(wall.slots.first)

    let entry = try journal.logSlot(slot.id)

    #expect(entry.coverURL == feedArt)
    #expect(entry.coverCredit == nil)
    #expect(try !journal.itemRecord(entry.id).needsStorePageForCover)
    // The wall credits neither the slot's nor its own cover to Apple.
    #expect(slot.coverCredit == nil)
    #expect(wall.coverCredit == nil)
  }

  /// A feed's artwork needs no store page: the launch pass doesn't keep linking one.
  @Test func aFeedCoverNeverWaitsForAStorePage() throws {
    let journal = try makeJournal()
    let entry = try journal.logItem(
      Candidate(
        title: "Tesla", creator: "Acquired", mediaType: .podcastEpisode, year: nil,
        coverURL: feedArt, sourceURL: nil, externalID: "guid:tesla"))
    let record = try journal.itemRecord(entry.id)
    record.coverPageURLString = showPage.absoluteString

    #expect(record.coverCredit == nil)
    #expect(!record.needsStorePageForCover)
  }
}

/// Episodes logged straight from a search hit carry Apple's artwork (no feed is known then): a
/// launch pass finds the show's feed through Apple's directory and switches them to the feed's
/// artwork. One lookup and one feed per show, never in the way of logging.
@MainActor
@Suite struct PodcastFeedCoverPassTests {
  private let apple = URL(
    string:
      "https://is1-ssl.mzstatic.com/image/thumb/Podcasts112/v4/69/05/47/69054727-a4c6-cab6-961b-2cf5582ff031/mza_6775398164239740457.jpg/600x600bb.jpg"
  )!
  private let showArt = URL(
    string: "https://pbcdn1.podbean.com/imglogo/image-logo/4927577/HPMOR_carrot_small7x1jk.jpg")!
  private let showTitle = "Harry Potter and The Methods of Rationality Audiobook"

  private func transport(feed: Bool = true) throws -> RoutingTransport {
    var routes = [("itunes.apple.com/lookup", try fixture("itunes-lookup-hpmor-show"))]
    if feed {
      routes.append(("feed.podbean.com", try fixture("rss-hpmor-audiobook", extension: "xml")))
    }
    return RoutingTransport(routes)
  }

  /// As Apple's episode search gives it: its own Apple page names the show.
  private func logFromSearch(
    _ journal: Journal, title: String, externalID: String, trackID: Int = 1_000_532_682_249
  ) throws -> LoggedItem {
    try journal.logItem(
      Candidate(
        title: title, creator: showTitle, mediaType: .podcastEpisode, year: 2021,
        coverURL: apple,
        sourceURL: URL(
          string: "https://podcasts.apple.com/us/podcast/episode/id1465181848?i=\(trackID)&uo=4"),
        externalID: externalID))
  }

  @Test func anEpisodeFromSearchSwitchesToTheShowsFeedArtwork() async throws {
    let journal = try makeJournal()
    let entry = try logFromSearch(
      journal, title: "Chapter 1: A Day of Very Low Probability",
      externalID: "guid:voraces.podbean.com/d6d93ecf-057b-30b1-b61b-1248f6f36a73")
    #expect(entry.coverCredit?.source == .applePodcasts)

    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: try transport()), pause: .zero)

    let after = try #require(try journal.item(entry.id))
    #expect(after.coverURL == showArt)
    #expect(after.coverCredit == nil)
    #expect(try !journal.itemRecord(entry.id).needsStorePageForCover)
  }

  /// The episode's own artwork in the feed, matched by title when its ID is Apple's.
  @Test func anEpisodeWithItsOwnArtworkInTheFeedTakesIt() async throws {
    let journal = try makeJournal()
    let entry = try logFromSearch(
      journal, title: "Significant Digits (Chapter 1)", externalID: "itunes:1000655")

    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: try transport()), pause: .zero)

    #expect(
      try journal.item(entry.id)?.coverURL
        == URL(
          string:
            "https://pbcdn1.podbean.com/imglogo/ep-logo/pbblog4927577/Sig_Dig_Cover_2_copybifo7.jpg"
        ))
  }

  @Test func oneLookupAndOneFeedPerShow() async throws {
    let journal = try makeJournal()
    _ = try logFromSearch(journal, title: "Chapter 1", externalID: "itunes:1", trackID: 1)
    _ = try logFromSearch(journal, title: "Chapter 2", externalID: "itunes:2", trackID: 2)
    let network = try transport()

    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: network), pause: .zero)

    #expect(network.requested.count == 2)
    #expect(try journal.items().allSatisfy { $0.coverURL == showArt })
  }

  /// Offline, or the feed down: Apple's artwork stays, and the next launch tries again.
  @Test func aFeedThatCantBeReadIsTriedAgain() async throws {
    let journal = try makeJournal()
    let entry = try logFromSearch(journal, title: "Chapter 1", externalID: "itunes:1")

    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: try transport(feed: false)), pause: .zero)
    #expect(try journal.item(entry.id)?.coverURL == apple)

    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: try transport()), pause: .zero)
    #expect(try journal.item(entry.id)?.coverURL == showArt)
  }

  /// Once the feed was read, an entry isn't looked up again, even when the feed had no
  /// artwork; one with the feed's artwork already, or no Apple page, never is.
  @Test func eachEntryIsLookedUpOnce() async throws {
    let journal = try makeJournal()
    let entry = try logFromSearch(journal, title: "Chapter 1", externalID: "itunes:1")
    _ = try journal.logItem(
      Candidate(
        title: "Tesla", creator: "Acquired", mediaType: .podcastEpisode, year: nil,
        coverURL: showArt, sourceURL: nil, externalID: "guid:tesla"))
    _ = try journal.logItem(
      Candidate(
        title: "Typed", creator: "Somewhere", mediaType: .podcastEpisode, year: nil,
        coverURL: apple, sourceURL: nil, externalID: nil))
    let bare = RoutingTransport([
      ("itunes.apple.com/lookup", try fixture("itunes-lookup-hpmor-show")),
      (
        "feed.podbean.com", Data("<rss><channel><item><title>A</title></item></channel></rss>".utf8)
      ),
    ])
    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: bare), pause: .zero)
    #expect(try journal.item(entry.id)?.coverURL == apple)
    let again = try transport()

    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: again), pause: .zero)

    #expect(again.requested.isEmpty)
  }

  /// A show added by hand to a list knows its feed: no lookup, the feed's artwork on the wall.
  @Test func aShowAddedToAListTakesItsFeedsArtwork() async throws {
    let journal = try makeJournal()
    let list = try journal.ensureWantTo()
    try journal.addSlot(
      Candidate(
        title: showTitle, creator: showTitle, mediaType: .podcastEpisode, year: nil,
        coverURL: apple, sourceURL: nil, externalID: SourceID.itunesShow.id(1_465_181_848),
        isPodcastShow: true, feedURL: URL(string: "https://feed.podbean.com/voraces/feed.xml")),
      to: list)
    let network = try transport()

    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: network), pause: .zero)

    #expect(network.requested.map { $0.host() } == ["feed.podbean.com"])
    let slot = try #require(try journal.collection(list)?.slots.first)
    #expect(slot.coverURL == showArt)
    #expect(slot.coverCredit == nil)
  }

  /// An episode added by hand from search: its Apple page names the show.
  @Test func anEpisodeAddedToAListTakesItsFeedsArtwork() async throws {
    let journal = try makeJournal()
    let list = try journal.ensureWantTo()
    try journal.addSlot(
      Candidate(
        title: "Chapter 1: A Day of Very Low Probability", creator: showTitle,
        mediaType: .podcastEpisode, year: nil, coverURL: apple,
        sourceURL: URL(string: "https://podcasts.apple.com/us/podcast/x/id1465181848?i=1"),
        externalID: "itunes:1"),
      to: list)

    await journal.useFeedCoversForPodcasts(
      using: ITunesPodcastSource(transport: try transport()), pause: .zero)

    #expect(try journal.collection(list)?.slots.first?.coverURL == showArt)
  }
}
