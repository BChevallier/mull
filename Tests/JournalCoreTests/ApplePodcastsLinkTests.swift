import Foundation
import Testing

@testable import JournalCore

/// An episode logged from a podcast's wall shows Apple's artwork, so its "View in Apple Podcasts"
/// credit needs an Apple page: the episode's own when Apple listed it, else the show's (episodes
/// older than Apple's newest 200 come from the feed, with the show's own web page).
@MainActor
@Suite struct ApplePodcastsLinkTests {
  private let artwork = URL(string: "https://is1-ssl.mzstatic.com/image/thumb/acquired.jpg")!
  private let showPage = URL(string: "https://podcasts.apple.com/podcast/id1050462261")!

  private func acquired(in journal: Journal, episodeURL: URL) throws -> UUID {
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: SourceID.itunesShow.id(1_050_462_261),
        slots: [
          CollectionSlot(
            id: "guid:tesla", title: "Tesla", mediaType: .podcastEpisode, url: episodeURL,
            coverURL: artwork)
        ]))
    return try #require(try journal.collection(id)?.slots.first?.id)
  }

  @Test func anEpisodeFromTheFeedLinksToTheShowsApplePage() throws {
    let journal = try makeJournal()
    let slot = try acquired(
      in: journal, episodeURL: URL(string: "https://www.acquired.fm/episodes/tesla")!)

    let entry = try journal.logSlot(slot)

    #expect(entry.coverCredit == CoverCredit(source: .applePodcasts, url: showPage))
    // Its own page still links beside it.
    #expect(entry.link == URL(string: "https://www.acquired.fm/episodes/tesla"))
  }

  @Test func anEpisodeAppleListedKeepsItsOwnApplePage() throws {
    let journal = try makeJournal()
    let own = URL(string: "https://podcasts.apple.com/us/podcast/tesla/id1050462261?i=1000")!
    let slot = try acquired(in: journal, episodeURL: own)

    #expect(try journal.logSlot(slot).coverCredit?.url == own)
  }

  /// Episodes logged before this was fixed get the show's page on the next refresh.
  @Test func episodesLoggedEarlierGetTheShowsPage() async throws {
    let journal = try makeJournal()
    _ = try acquired(
      in: journal, episodeURL: URL(string: "https://www.acquired.fm/episodes/tesla")!)
    let earlier = try journal.logItem(
      Candidate(
        title: "Tesla", creator: "Acquired", mediaType: .podcastEpisode, year: nil,
        coverURL: artwork, sourceURL: URL(string: "https://www.acquired.fm/episodes/tesla"),
        externalID: "guid:tesla"))
    #expect(earlier.coverCredit?.url == nil)

    try journal.linkApplePodcastsPages()

    #expect(try journal.item(earlier.id)?.coverCredit?.url == showPage)
  }

  /// Picked in the show's sheet from its feed: the show's Apple page, its own page beside it.
  @Test func anEpisodePickedInTheShowsSheetLinksToTheShowsApplePage() throws {
    let journal = try makeJournal()
    let show = Candidate(
      title: "Acquired", creator: "Ben Gilbert and David Rosenthal", mediaType: .podcastEpisode,
      year: nil, coverURL: artwork, sourceURL: showPage,
      externalID: SourceID.itunesShow.id(1_050_462_261), isPodcastShow: true)
    let episode = PodcastEpisode(
      guid: "tesla", title: "Tesla", published: nil, durationMinutes: 180,
      url: URL(string: "https://www.acquired.fm/episodes/tesla"), externalID: nil)

    let entry = try journal.logPodcastEpisode(episode, of: show)

    #expect(entry.coverCredit == CoverCredit(source: .applePodcasts, url: showPage))
    #expect(entry.link == URL(string: "https://www.acquired.fm/episodes/tesla"))
  }
}
