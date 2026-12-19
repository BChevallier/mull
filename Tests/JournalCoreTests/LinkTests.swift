import Foundation
import Testing

@testable import JournalCore

private func html(_ name: String) throws -> Data {
  let url = try #require(
    Bundle(for: LinkBundleToken.self).url(forResource: name, withExtension: "html"))
  return try Data(contentsOf: url)
}
private final class LinkBundleToken {}

@Suite struct YouTubeLinkTests {
  @Test(arguments: [
    "https://www.youtube.com/watch?v=UF8uR6Z6KLc",
    "https://youtube.com/watch?v=UF8uR6Z6KLc&t=42s",
    "https://m.youtube.com/watch?feature=share&v=UF8uR6Z6KLc",
    "https://youtu.be/UF8uR6Z6KLc?si=abc",
    "https://www.youtube.com/shorts/UF8uR6Z6KLc",
    "youtube.com/watch?v=UF8uR6Z6KLc",
  ])
  func everyCommonLinkFormFindsTheVideo(link: String) {
    #expect(LinkResolver.youTubeVideoID(in: LinkResolver.url(from: link)!) == "UF8uR6Z6KLc")
  }

  @Test func aVideoLinkResolvesTitleChannelAndThumbnail() async throws {
    let transport = RoutingTransport([
      ("youtube.com/oembed", try fixture("youtube-oembed-stanford"))
    ])
    let resolver = LinkResolver(transport: transport)

    let hit = try #require(await resolver.resolve("https://youtu.be/UF8uR6Z6KLc?si=abc").candidate)

    #expect(hit.title == "Steve Jobs' 2005 Stanford Commencement Address")
    #expect(hit.creator == "Stanford")
    #expect(hit.mediaType == .video)
    #expect(hit.coverURL?.host() == "i.ytimg.com")
    #expect(hit.externalID == "youtube:UF8uR6Z6KLc")
    #expect(hit.sourceURL == URL(string: "https://www.youtube.com/watch?v=UF8uR6Z6KLc"))
  }
}

@Suite struct ArticleLinkTests {
  @Test func openGraphTagsGiveTheTitle() async throws {
    let transport = RoutingTransport([
      ("wikipedia.org", try html("article-wikipedia-royal-game"))
    ])
    let resolver = LinkResolver(transport: transport)

    let hit = try #require(
      await resolver.resolve("https://en.wikipedia.org/wiki/The_Royal_Game").candidate)

    #expect(hit.title == "The Royal Game")  // " - Wikipedia" is the site, not the title
    #expect(hit.mediaType == .article)
    #expect(hit.creator == "Wikipedia")
    #expect(hit.coverURL?.host() == "upload.wikimedia.org")
  }

  @Test func aPageWithoutOpenGraphUsesItsTitleTag() async throws {
    let transport = RoutingTransport([
      ("paulgraham.com", try html("article-paulgraham-greatwork"))
    ])
    let resolver = LinkResolver(transport: transport)

    let hit = try #require(
      await resolver.resolve("https://paulgraham.com/greatwork.html").candidate)

    #expect(hit.title == "How to Do Great Work")
    #expect(hit.creator == "paulgraham.com")
    #expect(hit.mediaType == .article)
  }

  @Test func siteNameImageAndEntitiesAreRead() async throws {
    let page = """
      <html><head>
      <meta content="Ben &amp; Jerry&#39;s &quot;Story&quot; | The Example Times" property="og:title">
      <meta property="og:site_name" content="The Example Times" />
      <meta property="og:image" content="https://example.com/cover.jpg">
      </head></html>
      """
    let resolver = LinkResolver(transport: RoutingTransport([("example.com", Data(page.utf8))]))

    let hit = try #require(await resolver.resolve("https://example.com/a/1").candidate)

    #expect(hit.title == "Ben & Jerry's \"Story\"")
    #expect(hit.creator == "The Example Times")
    #expect(hit.coverURL == URL(string: "https://example.com/cover.jpg"))
  }

  /// A page can name any URL as its image: only web addresses are taken, never a file on
  /// this Mac or another scheme.
  @Test(arguments: [
    "file:///etc/hosts", "file:///tmp/secret.png", "ftp://example.com/c.jpg",
    "data:image/png;base64,AAAA", "javascript:alert(1)",
  ])
  func anImageThatIsntOnTheWebIsIgnored(image: String) async throws {
    let page = """
      <html><head><meta property="og:title" content="A page">
      <meta property="og:image" content="\(image)"></head></html>
      """
    let resolver = LinkResolver(transport: RoutingTransport([("example.com", Data(page.utf8))]))

    let hit = try #require(await resolver.resolve("https://example.com/a/1").candidate)

    #expect(hit.coverURL == nil)
  }

  @Test func aVideoPageElsewhereCountsAsAVideo() async throws {
    let page = #"<meta property="og:type" content="video.other"><title>A talk</title>"#
    let resolver = LinkResolver(transport: RoutingTransport([("vimeo.com", Data(page.utf8))]))

    let hit = try #require(await resolver.resolve("https://vimeo.com/123").candidate)

    #expect(hit.mediaType == .video)
  }

  @Test func podcastLinksArePodcastEpisodes() async throws {
    let page = #"<meta property="og:title" content="Tesla"><title>x</title>"#
    let resolver = LinkResolver(
      transport: RoutingTransport([("podcasts.apple.com", Data(page.utf8))]))

    let hit = try #require(
      await resolver.resolve("https://podcasts.apple.com/us/podcast/tesla/id1050462261?i=1")
        .candidate)

    #expect(hit.mediaType == .podcastEpisode)
  }

  @Test func anApplePodcastsEpisodeTakesTheShowAsItsCreator() async throws {
    // As served on 2026-11-26 for Acquired's "Tesla" episode (trimmed to the relevant tags).
    let page = """
      <head><title>Tesla - Acquired - Apple Podcasts</title>
      <meta property="og:title" content="Tesla">
      <meta property="og:site_name" content="Apple Podcasts"></head>
      """
    let resolver = LinkResolver(
      transport: RoutingTransport([("podcasts.apple.com", Data(page.utf8))]))

    let hit = try #require(
      await resolver.resolve(
        "https://podcasts.apple.com/us/podcast/tesla/id1050462261?i=1000428067450"
      ).candidate)

    #expect(hit.title == "Tesla")
    #expect(hit.creator == "Acquired")
    #expect(hit.mediaType == .podcastEpisode)
  }

  @Test func anUnreachablePageStillGivesAnItemFromTheLink() async throws {
    let resolver = LinkResolver(transport: RoutingTransport([]))

    let result = await resolver.resolve("https://www.example.org/essays/how-to-think-clearly")
    let hit = try #require(result.candidate)

    #expect(hit.title == "How to think clearly")
    #expect(hit.creator == "example.org")
    #expect(hit.mediaType == .article)
    #expect(result.failed)
  }
}

@Suite struct LinkRoutingTests {
  @Test func aPastedLinkIsResolvedNotSearched() async throws {
    let searchTransport = FakeTransport(Data(#"{"docs":[]}"#.utf8))
    let lookup = Lookup(
      sources: [OpenLibrarySource(transport: searchTransport)],
      links: LinkResolver(
        transport: RoutingTransport([("youtube.com/oembed", try fixture("youtube-oembed-stanford"))]
        )
      ))

    let result = await lookup.search("https://youtu.be/UF8uR6Z6KLc")

    #expect(result.isLink)
    #expect(result.candidates.map(\.mediaType) == [.video])
    #expect(searchTransport.requested.isEmpty)
  }

  @Test(arguments: ["Steve Jobs Aspen", "youtube talk about design", "e.g. notes"])
  func ordinaryTextIsSearched(text: String) async {
    let searchTransport = FakeTransport(Data(#"{"docs":[]}"#.utf8))
    let lookup = Lookup(sources: [OpenLibrarySource(transport: searchTransport)])

    let result = await lookup.search(text)

    #expect(!result.isLink)
    #expect(searchTransport.requested.count == 1)
  }
}

/// Apple TV pages (recorded 30 Nov 2026): "Watch Severance - Show - Apple TV".
@Suite struct AppleTVLinkTests {
  private let severance = "https://tv.apple.com/us/show/severance/umc.cmc.1srk2goyh2q2zdxcx605w8vtx"

  @Test func aShowPageIsASeriesNamedAfterTheShow() async throws {
    let resolver = LinkResolver(
      transport: RoutingTransport([("tv.apple.com", try html("appletv-severance"))]))

    let hit = try #require(await resolver.resolve(severance).candidate)

    #expect(hit.title == "Severance")
    #expect(hit.creator == "Severance")
    #expect(hit.mediaType == .series)
    #expect(hit.coverURL?.host() == "is1-ssl.mzstatic.com")
    #expect(hit.sourceURL == URL(string: severance))
  }

  @Test func aMoviePageIsAFilm() async throws {
    // Same shape as the show page's tags (no movie page was recorded).
    let page = """
      <html><head>
      <title>\u{200E}Watch F1 The Movie - Apple TV</title>
      <meta property="og:title" content="Watch F1 The Movie - Apple TV">
      <meta property="og:image" content="https://is1-ssl.mzstatic.com/image/thumb/a/1200x675.jpg">
      </head></html>
      """
    let resolver = LinkResolver(
      transport: RoutingTransport([("tv.apple.com", Data(page.utf8))]))

    let hit = try #require(
      await resolver.resolve("https://tv.apple.com/us/movie/f1-the-movie/umc.cmc.3t6dvnnr")
        .candidate)

    #expect(hit.title == "F1 The Movie")
    #expect(hit.mediaType == .film)
    #expect(hit.creator == nil)  // the page doesn't name the director
  }

  @Test func offlineTheLinkStillGivesATitleAndType() async throws {
    let resolver = LinkResolver(transport: RoutingTransport([]))

    let hit = try #require(await resolver.resolve(severance).candidate)

    #expect(hit.title.lowercased() == "severance")
    #expect(hit.mediaType == .series)
  }
}

/// Pages that say what they are (Open Graph `og:type`): films, series and books. Letterboxd,
/// Goodreads and Vimeo recorded 19 Dec 2026 (head tags only); IMDb answers scripts with a
/// challenge page, so its pages are rebuilt from the tags it serves browsers.
@Suite struct PageTypeLinkTests {
  private func resolve(_ link: String, _ fixtureName: String) async throws -> Candidate {
    let host = try #require(URL(string: link)?.host())
    let resolver = LinkResolver(transport: RoutingTransport([(host, try html(fixtureName))]))
    return try #require(await resolver.resolve(link).candidate)
  }

  @Test func anIMDbFilmPageIsAFilm() async throws {
    let hit = try await resolve("https://www.imdb.com/title/tt0050083/", "page-imdb-12-angry-men")

    #expect(hit.mediaType == .film)
    #expect(hit.title == "12 Angry Men")  // without the year, rating and genres
    #expect(hit.year == 1957)
    #expect(hit.creator == nil)  // the page doesn't name the director
    #expect(hit.coverURL?.host() == "m.media-amazon.com")
    #expect(hit.wordCount == nil)
  }

  @Test func aLetterboxdFilmPageIsAFilmByItsDirector() async throws {
    let hit = try await resolve(
      "https://letterboxd.com/film/12-angry-men/", "page-letterboxd-12-angry-men")

    #expect(hit.mediaType == .film)
    #expect(hit.title == "12 Angry Men")
    #expect(hit.year == 1957)
    #expect(hit.creator == "Sidney Lumet")
  }

  @Test func anIMDbSeriesPageIsASeriesNamedAfterTheShow() async throws {
    let hit = try await resolve(
      "https://www.imdb.com/title/tt0903747/", "page-imdb-breaking-bad")

    #expect(hit.mediaType == .series)
    #expect(hit.title == "Breaking Bad")
    #expect(hit.creator == "Breaking Bad")
    #expect(hit.year == 2008)
  }

  @Test func anIMDbEpisodePageIsItsShow() async throws {
    let hit = try await resolve(
      "https://www.imdb.com/title/tt0959621/", "page-imdb-breaking-bad-pilot")

    #expect(hit.mediaType == .series)
    #expect(hit.title == "Breaking Bad")
    #expect(hit.creator == "Breaking Bad")
  }

  @Test func anIMDbEpisodePageNamesItsEpisode() async throws {
    let link = "https://www.imdb.com/title/tt1054724/"
    let resolver = LinkResolver(
      transport: RoutingTransport([
        ("imdb.com", try html("page-imdb-breaking-bad-cats-in-the-bag"))
      ]))

    let result = await resolver.resolve(link)

    #expect(result.candidate?.title == "Breaking Bad")
    #expect(result.episode == PageEpisode(title: "Cat's in the Bag...", place: nil))
  }

  @Test func anEpisodePageStatingItsPlaceGivesIt() async throws {
    let page = Data(
      """
      <html><head>
      <meta property="og:title" content="&quot;Breaking Bad&quot; Bit by a Dead Bee (TV Episode 2009)"/>
      <meta property="og:type" content="video.episode"/>
      <meta property="og:description" content="S2.E3 ∙ Walt and Jesse try to cover their tracks."/>
      </head><body></body></html>
      """.utf8)
    let resolver = LinkResolver(transport: RoutingTransport([("imdb.com", page)]))

    let result = await resolver.resolve("https://www.imdb.com/title/tt1232248/")

    #expect(
      result.episode
        == PageEpisode(title: "Bit by a Dead Bee", place: EpisodePlace(season: 2, episode: 3)))
  }

  @Test(arguments: [
    "https://www.imdb.com/title/tt0903747/", "https://www.imdb.com/title/tt0050083/",
  ])
  func aShowOrFilmPageNamesNoEpisode(link: String) async throws {
    let page = link.contains("0903747") ? "page-imdb-breaking-bad" : "page-imdb-12-angry-men"
    let resolver = LinkResolver(transport: RoutingTransport([("imdb.com", try html(page))]))

    #expect(await resolver.resolve(link).episode == nil)
  }

  @Test func aGoodreadsBookPageIsABookByItsAuthor() async throws {
    let hit = try await resolve(
      "https://www.goodreads.com/book/show/68428.The_Final_Empire", "page-goodreads-mistborn")

    #expect(hit.mediaType == .book)
    #expect(hit.title == "Mistborn: The Final Empire (Mistborn, #1)")
    #expect(hit.creator == "Brandon Sanderson")
    #expect(hit.wordCount == nil)
  }

  @Test func anyOtherVideoPageStaysAVideo() async throws {
    let hit = try await resolve("https://vimeo.com/76979871", "page-vimeo-player")

    #expect(hit.mediaType == .video)
    #expect(hit.title == "The New Vimeo Player (You Know, For Videos)")
    #expect(hit.creator == "Vimeo")
  }

  @Test(arguments: [
    ("book", MediaType.book), ("books.book", .book), ("video.movie", .film),
    ("video.tv_show", .series), ("video.episode", .series), ("video.other", .video),
    ("books.author", .article), ("profile", .article), ("website", .article),
    ("article", .article),
  ])
  func theTypeTagDecides(type: String, expected: MediaType) async throws {
    let page = """
      <head><meta property="og:type" content="\(type)">
      <meta property="og:title" content="Something"></head>
      """
    let resolver = LinkResolver(transport: RoutingTransport([("example.com", Data(page.utf8))]))

    let hit = try #require(await resolver.resolve("https://example.com/x").candidate)

    #expect(hit.mediaType == expected)
  }

  @Test func aBookPageThatDoesntNameItsAuthorHasNone() async throws {
    let page = """
      <head><meta property="og:type" content="book"><meta property="og:title" content="Dune">
      <meta property="og:site_name" content="Some Shop"></head>
      """
    let resolver = LinkResolver(transport: RoutingTransport([("example.com", Data(page.utf8))]))

    let hit = try #require(await resolver.resolve("https://example.com/dune").candidate)

    #expect(hit.title == "Dune")
    #expect(hit.creator == nil)  // the shop didn't write it
  }

  @Test func aPastedFilmLinkIsAFilm() async throws {
    let lookup = Lookup(
      sources: [],
      links: LinkResolver(
        transport: RoutingTransport([("letterboxd.com", try html("page-letterboxd-12-angry-men"))])
      ))

    let result = await lookup.search("https://letterboxd.com/film/12-angry-men/")

    #expect(result.isLink)
    #expect(result.candidates.map(\.mediaType) == [.film])
  }

  @Test func podcastSitesComeFirst() async throws {
    let page = """
      <head><meta property="og:type" content="video.episode">
      <meta property="og:title" content="Tesla"></head>
      """
    let resolver = LinkResolver(
      transport: RoutingTransport([("overcast.fm", Data(page.utf8))]))

    let hit = try #require(await resolver.resolve("https://overcast.fm/+abc").candidate)

    #expect(hit.mediaType == .podcastEpisode)
  }
}
