import Foundation
import SwiftData

extension Journal {
  /// The episode after the furthest one logged for this show (by season and episode, not by
  /// date), the first one for a show not logged yet, `nil` after the final one.
  public func nextEpisode(ofShow show: String, in episodes: [TVEpisode]) throws -> TVEpisode? {
    guard let furthest = try furthestEpisode(ofShow: show) else { return episodes.first }
    return episodes.first { $0.place > furthest }
  }

  /// Logs one episode: its name as title, the show as creator, its place and runtime, the
  /// show's poster (no stills: they give the plot away) and the episode's TVmaze page.
  @discardableResult
  public func logEpisode(_ episode: TVEpisode, of show: Candidate) throws -> LoggedItem {
    let title = episode.name.isEmpty ? "\(show.title) \(episode.place.label)" : episode.name
    let record = ItemRecord(title: title, mediaType: .series, loggedAt: now())
    record.creator = show.title
    record.season = episode.place.season
    record.episode = episode.place.episode
    record.durationMinutes = episode.runtimeMinutes
    record.coverURLString = show.coverURL?.absoluteString
    record.coverPageURLString = show.sourceURL?.absoluteString
    record.sourceURLString = episode.url?.absoluteString
    record.externalID = episode.externalID
    context.insert(record)
    try replaceEpisodeFields(of: record)
    try commit()
    return LoggedItem(record)
  }

  /// Logs one podcast episode picked in its show's sheet: the show as creator, the episode's
  /// cover (from the feed, as its slot on the show's wall has; the show's when it has none), its
  /// length and page.
  @discardableResult
  public func logPodcastEpisode(_ episode: PodcastEpisode, of show: Candidate) throws
    -> LoggedItem
  {
    let entry = try logItem(
      Candidate(
        title: episode.title, creator: show.title, mediaType: .podcastEpisode,
        year: episode.published.map { Calendar(identifier: .gregorian).component(.year, from: $0) },
        coverURL: episode.artworkURL ?? show.coverURL, sourceURL: episode.url,
        externalID: episode.guid.map { SourceID.guid.id($0) } ?? episode.externalID,
        durationMinutes: episode.durationMinutes, genre: show.genre))
    // Apple's artwork (the feed had none), the episode's page from its feed: the credit under
    // the artwork links to the show's Apple page.
    let record = try itemRecord(entry.id)
    guard record.needsStorePageForCover, let page = show.sourceURL,
      page.host()?.hasSuffix("apple.com") == true
    else { return entry }
    record.coverPageURLString = page.absoluteString
    try commit()
    return LoggedItem(record)
  }

  /// A podcast's next episode: the one after the furthest one logged (by the list's order,
  /// matched by GUID, else by title), the first one for a podcast not logged yet, `nil` after
  /// the last.
  public func nextPodcastEpisode(of show: String, in episodes: [PodcastEpisode]) throws
    -> PodcastEpisode?
  {
    let logged = try showRecords(of: show, type: .podcastEpisode)
    // Logged with a GUID: matched by it only (titles like "Bonus" repeat). Others by title.
    let guids = Set(logged.compactMap(\.externalID).filter { $0.hasPrefix(SourceID.guid.prefix) })
    let titles = Set(
      logged.filter { $0.externalID?.hasPrefix(SourceID.guid.prefix) != true }.map(\.title))
    let furthest = episodes.lastIndex { episode in
      if let guid = episode.guid, guids.contains(SourceID.guid.id(guid)) { return true }
      return titles.contains(episode.title)
    }
    guard let furthest else { return episodes.first }
    let next = episodes.index(after: furthest)
    return next < episodes.endIndex ? episodes[next] : nil
  }

  /// Makes a typed Series entry an episode of `show`. Its length stays as typed.
  public func setEpisode(of itemID: UUID, show: String, season: Int, episode: Int) throws {
    let name = show.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, season > 0, episode > 0 else { throw JournalError.invalidEpisode }
    let record = try itemRecord(itemID)
    record.creator = name
    record.season = season
    record.episode = episode
    try commit()
  }

  /// A series' episodes, newest first.
  private func episodeRecords(of show: String) throws -> [ItemRecord] {
    try showRecords(of: show, type: .series).filter { $0.episodePlace != nil }
  }

  /// Every entry of a show of this type, newest first.
  func showRecords(of show: String, type: MediaType) throws -> [ItemRecord] {
    let raw = type.rawValue
    return try context.fetch(
      FetchDescriptor<ItemRecord>(
        predicate: #Predicate { $0.mediaTypeRaw == raw && $0.creator == show },
        sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]))
  }

  /// The furthest place logged for a show (its episodes, matched by the show's name).
  func furthestEpisode(ofShow show: String) throws -> EpisodePlace? {
    try episodeRecords(of: show).compactMap(\.episodePlace).max()
  }
}
