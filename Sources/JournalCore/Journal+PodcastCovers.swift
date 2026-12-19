import Foundation
import SwiftData

extension Journal {
  /// Marks a podcast entry whose show's feed was read for its cover (in `enrichmentVersion`,
  /// which only books use otherwise), so it isn't looked up again.
  static let podcastCoverPass = 1

  /// Switches podcast covers taken from Apple to the publisher's artwork from the show's feed:
  /// the episode's own there, else the show's. Apple allows its artwork only next to a link to
  /// its store. It covers entries (an episode logged straight from a search hit knows no feed,
  /// and older entries took Apple's) and slots added to a list by hand; a podcast's own wall
  /// follows its feed at its next refresh.
  ///
  /// One show at a time, with a pause between: Apple's directory for the feed's address (a show
  /// slot knows it already), then the feed. Logging never waits for it. Offline, a server down
  /// or a feed that can't be read: everything stays for next time. An entry whose feed was read,
  /// or whose show Apple no longer knows, isn't looked up again.
  public func useFeedCoversForPodcasts(
    using source: ITunesPodcastSource = ITunesPodcastSource(), pause: Duration = .seconds(1)
  ) async {
    for (index, show) in podcastCoversFromApple().enumerated() {
      if index > 0 { try? await Task.sleep(for: pause) }
      var feedURL = show.feedURL
      if feedURL == nil, let id = show.appleID {
        do {
          feedURL = try await source.show(id: id)?.feedURL
        } catch {
          continue
        }
        // Apple doesn't know the show, or lists no feed: there is nothing to look up.
        guard feedURL != nil else {
          markFeedRead(show.entries)
          continue
        }
      }
      guard let feedURL, let feed = try? await source.feed(at: feedURL) else { continue }
      switchCovers(of: show, to: feed)
    }
  }

  /// What one show's feed is read for.
  private struct ShowCovers {
    var appleID: String?
    var feedURL: URL?
    var entries: [UUID] = []
    var slots: [UUID] = []
  }

  /// Entries and hand-added slots showing Apple's artwork, by show, in the order first met.
  private func podcastCoversFromApple() -> [ShowCovers] {
    let podcast = MediaType.podcastEpisode.rawValue
    let pass = Self.podcastCoverPass
    let entries =
      (try? context.fetch(
        FetchDescriptor<ItemRecord>(
          predicate: #Predicate { $0.mediaTypeRaw == podcast && $0.enrichmentVersion < pass })))
      ?? []
    let slots =
      (try? context.fetch(
        FetchDescriptor<SlotRecord>(predicate: #Predicate { $0.mediaTypeRaw == podcast }))) ?? []
    var shows: [ShowCovers] = []
    var index: [String: Int] = [:]
    func add(appleID: String?, feedURL: URL?, entry: UUID? = nil, slot: UUID? = nil) {
      guard let key = appleID ?? feedURL?.absoluteString else { return }
      if index[key] == nil {
        index[key] = shows.count
        shows.append(ShowCovers(appleID: appleID, feedURL: feedURL))
      }
      let at = index[key]!
      if shows[at].feedURL == nil { shows[at].feedURL = feedURL }
      if let entry { shows[at].entries.append(entry) }
      if let slot { shows[at].slots.append(slot) }
    }
    for entry in entries where Self.isApplesArtwork(entry.coverURLString) {
      let pages = [entry.coverPageURLString, entry.sourceURLString]
      add(
        appleID: pages.lazy.compactMap(Self.applePodcastsShowID).first, feedURL: nil,
        entry: entry.id)
    }
    for slot in slots
    where slot.isAddedByHand && !slot.isRemoved && Self.isApplesArtwork(slot.coverURLString) {
      let appleID =
        slot.isShow
        ? SourceID.itunesShow.value(in: slot.sourceSlotID)
        : Self.applePodcastsShowID(in: slot.urlString)
      let feedURL = slot.isShow ? slot.feedURLString.flatMap(URL.init(string:)) : nil
      add(appleID: appleID, feedURL: feedURL, slot: slot.id)
    }
    return shows
  }

  /// Gives a show's entries and slots their cover from its feed (`PodcastFeed.read`): a show
  /// slot the show's artwork, an episode its own (matched by its GUID, else its title), else the
  /// show's. One the feed has none for keeps Apple's.
  private func switchCovers(
    of show: ShowCovers, to feed: (episodes: [PodcastEpisode], listed: Int, artworkURL: URL?)
  ) {
    let byGUID = Dictionary(
      feed.episodes.compactMap { episode in episode.guid.map { ($0, episode) } },
      uniquingKeysWith: { first, _ in first })
    let byTitle = Dictionary(
      feed.episodes.map { (TitleKey.of($0.title), $0) }, uniquingKeysWith: { first, _ in first })
    func cover(title: String, id: String?) -> URL? {
      let guid = id.flatMap { SourceID.guid.value(in: $0) ?? SourceID.podcastEpisode.value(in: $0) }
      let episode = guid.flatMap { byGUID[$0] } ?? byTitle[TitleKey.of(title)]
      return episode?.artworkURL ?? feed.artworkURL
    }
    // Read after the wait: the journal may have been re-read meanwhile (the app came forward),
    // and a record from the old context is no longer saved. Gone: skipped.
    for id in show.entries {
      guard let record = try? itemRecord(id) else { continue }
      if Self.isApplesArtwork(record.coverURLString),
        let found = cover(title: record.title, id: record.externalID)
      {
        record.coverURLString = found.absoluteString
        // The store page Apple's artwork was credited to; the feed's needs none.
        record.coverPageURLString = nil
      }
      record.enrichmentVersion = Self.podcastCoverPass
    }
    for id in show.slots {
      guard
        let slot = try? context.fetch(
          FetchDescriptor<SlotRecord>(predicate: #Predicate { $0.id == id })
        ).first, Self.isApplesArtwork(slot.coverURLString),
        let found = slot.isShow
          ? feed.artworkURL : cover(title: slot.title, id: slot.sourceSlotID)
      else { continue }
      slot.coverURLString = found.absoluteString
    }
    try? commit()
  }

  /// Entries whose show has no feed to read: not looked up again.
  private func markFeedRead(_ entries: [UUID]) {
    for id in entries { (try? itemRecord(id))?.enrichmentVersion = Self.podcastCoverPass }
    try? commit()
  }

  private static func isApplesArtwork(_ cover: String?) -> Bool {
    cover.flatMap(URL.init(string:))?.host()?.hasSuffix("mzstatic.com") == true
  }

  /// The show's Apple ID in its own or one of its episodes' Apple Podcasts page
  /// ("…/podcast/acquired/id1050462261?i=1000…" → "1050462261").
  static func applePodcastsShowID(in page: String?) -> String? {
    guard let page = page.flatMap(URL.init(string:)),
      ["podcasts.apple.com", "itunes.apple.com"].contains(page.host()?.lowercased()),
      let last = page.pathComponents.last, last.hasPrefix("id")
    else { return nil }
    let id = last.dropFirst(2)
    return !id.isEmpty && id.allSatisfy(\.isNumber) ? String(id) : nil
  }
}
