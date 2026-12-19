import Foundation
import Testing

@testable import JournalCore

/// A pasted Apple Podcasts or Spotify *show* link resolves to the show; episode links don't.
@Suite struct ShowLinkTests {
  @Test func anApplePodcastsShowLinkIsTheShow() async throws {
    let transport = RoutingTransport([
      ("itunes.apple.com/lookup", try fixture("itunes-lookup-hpmor-show"))
    ])

    let result = await LinkResolver(transport: transport).resolve(
      "https://podcasts.apple.com/us/podcast/harry-potter-and-the-methods-of-rationality-audiobook/id1465181848"
    )

    let show = try #require(result.candidate)
    #expect(show.isPodcastShow)
    #expect(show.title == "Harry Potter and The Methods of Rationality Audiobook")
    #expect(show.externalID == "itunes-show:1465181848")
    #expect(show.episodeCount == 137)
    #expect(show.feedURL != nil)
    #expect(!result.failed)
    #expect(transport.requested.first?.absoluteString.contains("id=1465181848") == true)
  }

  @Test func anApplePodcastsEpisodeLinkStaysAnEpisode() async throws {
    let transport = RoutingTransport([])

    let result = await LinkResolver(transport: transport).resolve(
      "https://podcasts.apple.com/us/podcast/chapter-1/id1465181848?i=1000532682249")

    let candidate = try #require(result.candidate)
    #expect(!candidate.isPodcastShow)
    #expect(candidate.mediaType == .podcastEpisode)
  }

  @Test func aSpotifyShowLinkIsMatchedOnAppleByTitle() async throws {
    let transport = RoutingTransport([
      ("open.spotify.com/show", try fixture("spotify-show-rogan", extension: "html")),
      ("itunes.apple.com/search", try fixture("itunes-shows-rogan")),
    ])

    let result = await LinkResolver(transport: transport).resolve(
      "https://open.spotify.com/show/4rOoJ6Egrf8K2IrywzwOMk?si=abc")

    let show = try #require(result.candidate)
    #expect(show.isPodcastShow)
    #expect(show.title == "The Joe Rogan Experience")
    #expect(show.externalID?.hasPrefix("itunes-show:") == true)
    #expect(show.feedURL != nil)
  }

  @Test func aSpotifyShowWithNoAppleMatchKeepsItsTitle() async throws {
    let transport = RoutingTransport([
      ("open.spotify.com/show", try fixture("spotify-show-rogan", extension: "html")),
      ("itunes.apple.com/search", Data(#"{"results":[]}"#.utf8)),
    ])

    let result = await LinkResolver(transport: transport).resolve(
      "https://open.spotify.com/show/4rOoJ6Egrf8K2IrywzwOMk")

    let show = try #require(result.candidate)
    #expect(show.isPodcastShow)
    #expect(show.title == "The Joe Rogan Experience")
    #expect(show.creator == "The Joe Rogan Experience")
    #expect(show.feedURL == nil)
    #expect(show.sourceURL?.host() == "open.spotify.com")
  }

  @Test func aSpotifyEpisodeLinkStaysAnEpisode() async throws {
    let transport = RoutingTransport([])

    let result = await LinkResolver(transport: transport).resolve(
      "https://open.spotify.com/episode/0abc")

    #expect(result.candidate?.isPodcastShow == false)
    #expect(result.candidate?.mediaType == .podcastEpisode)
  }

}
