import Foundation

/// A show's episode list by show ID, kept in memory (never on disk) so reopening a show's sheet
/// or the episode picker doesn't ask the service again. A list older than `lifetime` is asked for
/// again.
public final class EpisodeCache<List: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private let lifetime: TimeInterval
  private let now: @Sendable () -> Date
  private var lists: [String: (list: List, at: Date)] = [:]

  public init(lifetime: TimeInterval, now: @escaping @Sendable () -> Date = Date.init) {
    self.lifetime = lifetime
    self.now = now
  }

  public subscript(showID: String) -> List? {
    get {
      lock.withLock {
        guard let entry = lists[showID], now().timeIntervalSince(entry.at) < lifetime
        else { return nil }
        return entry.list
      }
    }
    set { lock.withLock { lists[showID] = newValue.map { ($0, now()) } } }
  }
}

/// Podcast episode lists, kept for a day: feeds gain episodes.
public typealias PodcastEpisodeCache = EpisodeCache<PodcastShowEpisodes>

/// TVmaze episode lists, kept for the session.
public typealias TVmazeEpisodeCache = EpisodeCache<TVShowEpisodes>

private let podcastEpisodes = PodcastEpisodeCache()
private let tvmazeEpisodes = TVmazeEpisodeCache()

extension EpisodeCache<PodcastShowEpisodes> {
  public static var shared: PodcastEpisodeCache { podcastEpisodes }

  public convenience init(now: @escaping @Sendable () -> Date = Date.init) {
    self.init(lifetime: 24 * 3600, now: now)
  }
}

extension EpisodeCache<TVShowEpisodes> {
  public static var shared: TVmazeEpisodeCache { tvmazeEpisodes }

  public convenience init() { self.init(lifetime: .infinity) }
}
