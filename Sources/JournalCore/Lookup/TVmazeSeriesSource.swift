import Foundation

/// Series from TVmaze's show search: free, no API key, data licensed CC BY-SA (credit TVmaze
/// by linking to the show's page). Chosen over the iTunes Search API, which misses most series.
public struct TVmazeSeriesSource: MetadataSource {
  public var media: Set<MediaType> { [.series] }
  private let transport: any HTTPTransport
  private let limit: Int
  private let cache: TVmazeEpisodeCache

  public init(
    transport: any HTTPTransport = URLSessionTransport(), limit: Int = 6,
    cache: TVmazeEpisodeCache = .shared
  ) {
    self.transport = transport
    self.limit = limit
    self.cache = cache
  }

  public func search(_ text: String) async throws -> [Candidate] {
    var components = URLComponents(string: "https://api.tvmaze.com/search/shows")!
    components.queryItems = [URLQueryItem(name: "q", value: text)]
    let data = try await transport.data(from: components.url!)
    let hits = try JSONDecoder().decode([Hit].self, from: data)
    return hits.prefix(limit).compactMap { hit -> Candidate? in
      let show = hit.show
      guard let name = show.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty
      else { return nil }
      return Candidate(
        title: name,
        creator: name,  // a series is its own creator
        mediaType: .series,
        year: show.premiered.flatMap { Int($0.prefix(4)) },
        coverURL: (show.image?.medium ?? show.image?.original).flatMap(URL.init(string:)),
        sourceURL: show.url.flatMap(URL.init(string:)),
        externalID: show.id.map { SourceID.tvmaze.id($0) },
        durationMinutes: show.averageRuntime ?? show.runtime,  // one episode
        network: show.network?.name ?? show.webChannel?.name,
        popularity: show.weight.map(Double.init))  // TVmaze's own measure of interest
    }
  }

  /// A show's episodes in order, and whether it has ended. One call ("embed=episodes").
  public func episodes(showID: String) async throws -> TVShowEpisodes {
    guard let id = Int(SourceID.tvmaze.value(in: showID) ?? showID) else {
      return TVShowEpisodes(hasEnded: false, episodes: [])
    }
    if let cached = cache[showID] { return cached }
    let url = URL(string: "https://api.tvmaze.com/shows/\(id)?embed=episodes")!
    let show = try JSONDecoder().decode(
      ShowWithEpisodes.self, from: try await transport.data(from: url))
    let episodes = (show.embedded?.episodes ?? []).compactMap { episode -> TVEpisode? in
      guard let season = episode.season, let number = episode.number, number > 0 else { return nil }
      return TVEpisode(
        id: episode.id, place: EpisodePlace(season: season, episode: number),
        name: episode.name ?? "", runtimeMinutes: episode.runtime,
        url: episode.url.flatMap(URL.init(string:)))
    }
    let list = TVShowEpisodes(hasEnded: show.status == "Ended", episodes: episodes.sorted())
    cache[showID] = list
    return list
  }

  private struct ShowWithEpisodes: Decodable {
    struct Embedded: Decodable { let episodes: [Episode]? }
    struct Episode: Decodable {
      let id: Int?
      let season: Int?
      let number: Int?
      let name: String?
      let runtime: Int?
      let url: String?
    }
    let status: String?
    let embedded: Embedded?

    enum CodingKeys: String, CodingKey {
      case status
      case embedded = "_embedded"
    }
  }

  private struct Hit: Decodable {
    struct Show: Decodable {
      struct Image: Decodable {
        let medium: String?
        let original: String?
      }
      struct Channel: Decodable { let name: String? }
      let id: Int?
      let name: String?
      let premiered: String?
      let runtime: Int?
      let averageRuntime: Int?
      let weight: Int?
      let url: String?
      let image: Image?
      let network: Channel?
      let webChannel: Channel?
    }
    let show: Show
  }
}

/// One episode in a show's list (TVmaze).
public struct TVEpisode: Equatable, Hashable, Sendable, Identifiable, Comparable {
  public let id: Int?
  public let place: EpisodePlace
  public let name: String
  public let runtimeMinutes: Int?
  public let url: URL?

  /// In broadcast order: by season, then episode.
  public static func < (a: TVEpisode, b: TVEpisode) -> Bool { a.place < b.place }

  /// How an episode logged from TVmaze is identified ("tvmaze-episode:12192").
  public var externalID: String? { id.map { SourceID.tvmazeEpisode.id($0) } }

  public init(id: Int?, place: EpisodePlace, name: String, runtimeMinutes: Int?, url: URL?) {
    self.id = id
    self.place = place
    self.name = name
    self.runtimeMinutes = runtimeMinutes
    self.url = url
  }
}

/// A show's episodes in order, and whether it has ended (no more to come).
public struct TVShowEpisodes: Equatable, Sendable {
  public let hasEnded: Bool
  public let episodes: [TVEpisode]

  public init(hasEnded: Bool, episodes: [TVEpisode]) {
    self.hasEnded = hasEnded
    self.episodes = episodes
  }

  /// The seasons in order, each with its episodes, for the picker.
  public var seasons: [(number: Int, episodes: [TVEpisode])] {
    Dictionary(grouping: episodes, by: \.place.season)
      .sorted { $0.key < $1.key }
      .map { (number: $0.key, episodes: $0.value.sorted()) }
  }

  /// The season the episode list opens on: the next episode's, or the last once everything
  /// is logged; `nil` without episodes.
  public func openingSeason(next: TVEpisode?) -> Int? {
    next?.place.season ?? seasons.last?.number
  }
}
