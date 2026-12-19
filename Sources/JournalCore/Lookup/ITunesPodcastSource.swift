import Foundation

/// Podcasts and their episodes from the Apple Podcasts directory (iTunes Search API): free, no
/// API key. Shows and episodes are two requests: in one, shows crowd the episodes out.
public struct ITunesPodcastSource: MetadataSource {
  public var media: Set<MediaType> { [.podcastEpisode] }
  private let transport: any HTTPTransport
  private let country: String
  private let limit: Int
  /// Few shows: search shows at most two anyway.
  private let showLimit = 3

  public init(
    transport: any HTTPTransport = URLSessionTransport(),
    country: String = Locale.current.region?.identifier ?? "US",
    limit: Int = 8
  ) {
    self.transport = transport
    self.country = country
    self.limit = limit
  }

  /// The podcasts themselves first, then episodes. A failed show search still gives episodes.
  public func search(_ text: String) async throws -> [Candidate] {
    async let shows = try? hits(text, entity: "podcast", limit: showLimit)
    async let episodes = hits(text, entity: "podcastEpisode", limit: limit)
    let showHits = (await shows ?? []).filter { $0.kind == "podcast" }.compactMap(Self.show)
    let episodeHits = try await episodes.filter { $0.kind != "podcast" }.compactMap(Self.episode)
    return showHits + episodeHits
  }

  /// Podcasts (not episodes) matching the text.
  public func shows(_ text: String) async throws -> [Candidate] {
    try await hits(text, entity: "podcast", limit: showLimit)
      .filter { $0.kind == "podcast" }.compactMap(Self.show)
  }

  /// One podcast by its Apple ID ("1465181848"), `nil` if Apple doesn't know it.
  public func show(id: String) async throws -> Candidate? {
    var components = URLComponents(string: "https://itunes.apple.com/lookup")!
    components.queryItems = [
      URLQueryItem(name: "id", value: id), URLQueryItem(name: "country", value: country),
    ]
    let data = try await transport.data(from: components.url!)
    return try JSONDecoder().decode(Response.self, from: data).results
      .first { $0.kind == "podcast" }.flatMap(Self.show)
  }

  private func hits(_ text: String, entity: String, limit: Int) async throws -> [Response.Hit] {
    var components = URLComponents(string: "https://itunes.apple.com/search")!
    components.queryItems = [
      URLQueryItem(name: "term", value: text),
      URLQueryItem(name: "media", value: "podcast"),
      URLQueryItem(name: "entity", value: entity),
      URLQueryItem(name: "country", value: country),
      URLQueryItem(name: "limit", value: String(limit)),
    ]
    let data = try await transport.data(from: components.url!)
    return try JSONDecoder().decode(Response.self, from: data).results
  }

  /// A show's episodes, oldest first: from its RSS feed (every episode), or from Apple when
  /// the feed fails or lists fewer (Apple lists at most the newest 200). Covers come from the
  /// feed whenever it could be read (`feedCovers`).
  public func episodes(of show: Candidate) async throws -> PodcastShowEpisodes {
    let count = show.episodeCount ?? 0
    var feed: [PodcastEpisode] = []
    var listed = 0
    var artwork: URL?
    if let url = show.feedURL, let read = try? await self.feed(at: url) {
      (feed, listed, artwork) = read
    }
    // The feed lists all Apple counts (trailers included, which Apple counts too): every episode.
    if !feed.isEmpty, listed >= count {
      return PodcastShowEpisodes(
        episodes: Self.feedCovers(feed, feed: feed, show: artwork), totalCount: feed.count,
        artworkURL: artwork)
    }
    do {
      let apple = try await appleEpisodes(of: show)
      if apple.episodes.count > feed.count {
        return PodcastShowEpisodes(
          episodes: Self.feedCovers(apple.episodes, feed: feed, show: artwork),
          totalCount: apple.totalCount, artworkURL: artwork)
      }
    } catch {
      if feed.isEmpty { throw error }
    }
    return PodcastShowEpisodes(
      episodes: Self.feedCovers(feed, feed: feed, show: artwork),
      totalCount: max(count, feed.count), artworkURL: artwork)
  }

  /// Each episode's cover from the publisher's feed: its own artwork there (an episode from
  /// Apple's list matched by its GUID), else the show's. Apple's artwork stays only when the
  /// feed has neither: Apple allows it only to promote its store, next to a link to it.
  static func feedCovers(_ episodes: [PodcastEpisode], feed: [PodcastEpisode], show: URL?)
    -> [PodcastEpisode]
  {
    let own = Dictionary(
      feed.compactMap { episode in episode.guid.map { ($0, episode.artworkURL) } },
      uniquingKeysWith: { first, _ in first })
    return episodes.map { episode in
      let fromFeed = episode.guid.flatMap { own[$0] ?? nil } ?? show
      return fromFeed.map(episode.withArtwork) ?? episode
    }
  }

  /// A show's RSS feed, read (`PodcastFeed.read`); `nil` when what came back isn't a feed.
  /// Throws when it can't be fetched.
  func feed(at url: URL) async throws -> (
    episodes: [PodcastEpisode], listed: Int, artworkURL: URL?
  )? {
    PodcastFeed.read(try await transport.data(from: Self.secure(url)))
  }

  /// Feeds listed as http are fetched over https (App Transport Security blocks http, and
  /// almost every host serves both).
  static func secure(_ url: URL) -> URL {
    guard url.scheme?.lowercased() == "http",
      var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    else { return url }
    components.scheme = "https"
    return components.url ?? url
  }

  /// A show's episodes from Apple, oldest first. Apple lists at most the newest 200.
  func appleEpisodes(of show: Candidate) async throws -> PodcastShowEpisodes {
    guard let id = show.externalID.flatMap(SourceID.itunesShow.value(in:)) else {
      return PodcastShowEpisodes(episodes: [], totalCount: 0)
    }
    var components = URLComponents(string: "https://itunes.apple.com/lookup")!
    components.queryItems = [
      URLQueryItem(name: "id", value: id),
      URLQueryItem(name: "entity", value: "podcastEpisode"),
      URLQueryItem(name: "limit", value: "200"),
      URLQueryItem(name: "country", value: country),
    ]
    let data = try await transport.data(from: components.url!)
    let response = try JSONDecoder().decode(EpisodeResponse.self, from: data)
    let formatter = ISO8601DateFormatter()
    let episodes = response.results.filter { $0.kind == "podcast-episode" }.compactMap {
      episode -> PodcastEpisode? in
      guard let title = episode.trackName?.trimmingCharacters(in: .whitespaces), !title.isEmpty
      else { return nil }
      return PodcastEpisode(
        guid: episode.episodeGuid, title: title,
        published: episode.releaseDate.flatMap(formatter.date(from:)),
        durationMinutes: episode.trackTimeMillis.map { Int((Double($0) / 60_000).rounded()) },
        url: episode.trackViewUrl.flatMap(URL.init(string:)),
        externalID: episode.trackId.map { SourceID.itunes.id($0) },
        artworkURL: episode.artworkUrl600.flatMap(URL.init(string:)))
    }
    return PodcastShowEpisodes(
      episodes: episodes.sorted { ($0.published ?? .distantPast) < ($1.published ?? .distantPast) },
      totalCount: max(show.episodeCount ?? 0, episodes.count))
  }

  private static func show(_ show: Response.Hit) -> Candidate? {
    guard let id = show.collectionId,
      let name = show.collectionName?.trimmingCharacters(in: .whitespaces), !name.isEmpty
    else { return nil }
    return Candidate(
      title: name, creator: name, mediaType: .podcastEpisode,
      year: show.releaseDate.flatMap { Int($0.prefix(4)) },
      coverURL: (show.artworkUrl600 ?? show.artworkUrl160).flatMap(URL.init(string:)),
      sourceURL: show.collectionViewUrl.flatMap(URL.init(string:)),
      externalID: SourceID.itunesShow.id(id), genre: show.primaryGenreName, isPodcastShow: true,
      episodeCount: show.trackCount, feedURL: show.feedUrl.flatMap(URL.init(string:)),
      host: show.artistName)
  }

  private static func episode(_ episode: Response.Hit) -> Candidate? {
    guard let title = episode.trackName?.trimmingCharacters(in: .whitespaces), !title.isEmpty
    else { return nil }
    return Candidate(
      title: title,
      // The show is the creator: People groups episodes by podcast. Trimmed as show names are.
      creator: episode.collectionName?.trimmingCharacters(in: .whitespaces),
      mediaType: .podcastEpisode,
      year: episode.releaseDate.flatMap { Int($0.prefix(4)) },
      coverURL: (episode.artworkUrl600 ?? episode.artworkUrl160).flatMap(URL.init(string:)),
      sourceURL: episode.trackViewUrl.flatMap(URL.init(string:)),
      externalID: episode.episodeGuid.map { SourceID.guid.id($0) }
        ?? episode.trackId.map { SourceID.itunes.id($0) },
      durationMinutes: episode.trackTimeMillis.map { Int((Double($0) / 60_000).rounded()) },
      genre: episode.genres?.first?.name)
  }

  private struct Response: Decodable {
    struct Hit: Decodable {
      let kind: String?
      let episodeGuid: String?
      let collectionId: Int?
      let artistName: String?
      let trackCount: Int?
      let feedUrl: String?
      let collectionViewUrl: String?
      let primaryGenreName: String?
      let trackId: Int?
      let trackName: String?
      let collectionName: String?
      let releaseDate: String?
      let artworkUrl160: String?
      let artworkUrl600: String?
      let trackViewUrl: String?
      let trackTimeMillis: Int?
      /// An object with a name for episodes, a plain string for shows.
      struct Genre: Decodable {
        let name: String?
        init(from decoder: any Decoder) throws {
          if let text = try? decoder.singleValueContainer().decode(String.self) {
            name = text
          } else {
            name = try decoder.container(keyedBy: Key.self).decodeIfPresent(
              String.self, forKey: .name)
          }
        }
        enum Key: String, CodingKey { case name }
      }
      let genres: [Genre]?
    }
    let results: [Hit]
  }

  private struct EpisodeResponse: Decodable {
    struct Episode: Decodable {
      let kind: String?
      let trackId: Int?
      let trackName: String?
      let releaseDate: String?
      let trackTimeMillis: Int?
      let episodeGuid: String?
      let trackViewUrl: String?
      let artworkUrl600: String?
    }
    let results: [Episode]
  }
}
/// One episode in a podcast's list (the show sheet).
public struct PodcastEpisode: Equatable, Hashable, Sendable, Identifiable {
  /// The feed's GUID: the same in the RSS feed and in Apple's directory.
  public let guid: String?
  public let title: String
  public let published: Date?
  public let durationMinutes: Int?
  public let url: URL?
  public let externalID: String?
  /// The feed's own episode number, when it gives one.
  public let number: Int?
  /// The feed's season, when it gives one (its numbers may start again each season).
  public let season: Int?
  /// A bonus episode, outside the show's numbered run.
  public let isBonus: Bool
  /// The episode's cover: its own artwork in the feed, else the show's there; Apple's only
  /// when the feed has neither or couldn't be read.
  public let artworkURL: URL?

  public var id: String { guid ?? externalID ?? title }

  public init(
    guid: String?, title: String, published: Date?, durationMinutes: Int?, url: URL?,
    externalID: String?, number: Int? = nil, season: Int? = nil, isBonus: Bool = false,
    artworkURL: URL? = nil
  ) {
    self.number = number
    self.season = season
    self.isBonus = isBonus
    self.artworkURL = artworkURL
    self.guid = guid
    self.title = title
    self.published = published
    self.durationMinutes = durationMinutes
    self.url = url
    self.externalID = externalID
  }

  /// The same episode with another cover.
  func withArtwork(_ artwork: URL) -> PodcastEpisode {
    PodcastEpisode(
      guid: guid, title: title, published: published, durationMinutes: durationMinutes, url: url,
      externalID: externalID, number: number, season: season, isBonus: isBonus,
      artworkURL: artwork)
  }
}

/// A podcast's episodes, oldest first, and how many it has in all (more than listed when only
/// part of the list could be read).
public struct PodcastShowEpisodes: Equatable, Sendable {
  public let episodes: [PodcastEpisode]
  public let totalCount: Int
  /// The show's own artwork, from its feed; `nil` when the feed has none or couldn't be read.
  public let artworkURL: URL?

  public init(episodes: [PodcastEpisode], totalCount: Int, artworkURL: URL? = nil) {
    self.episodes = episodes
    self.totalCount = totalCount
    self.artworkURL = artworkURL
  }

  /// Every episode is listed.
  public var isComplete: Bool { episodes.count >= totalCount }
}
