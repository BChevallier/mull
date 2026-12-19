import Foundation
import SwiftData

/// The media types mull knows. The raw values are stored, so never rename them.
/// Codable by its raw value, so decoding refuses a type mull doesn't know.
public enum MediaType: String, Codable, Sendable, CaseIterable {
  case video
  case podcastEpisode
  case book
  case article
  /// Films, documentaries included.
  case film
  /// A show's episodes, each an entry.
  case series
}

extension MediaType {
  /// The order of the hours bar, the legend and every list of media: the usually largest first.
  public static let ordered: [MediaType] = [
    .podcastEpisode, .book, .video, .article, .film, .series,
  ]
}

/// Where an item stands. Stored as `isInProgress` + `isStopped`, so records written before
/// Stopped existed keep their meaning.
public enum ItemStatus: Sendable {
  case finished
  case inProgress
  case stopped
}

/// Which episode of a series an entry is.
public struct EpisodePlace: Equatable, Hashable, Sendable, Comparable {
  public var season: Int
  public var episode: Int

  public init(season: Int, episode: Int) {
    self.season = season
    self.episode = episode
  }

  /// In broadcast order: by season, then episode.
  public static func < (a: EpisodePlace, b: EpisodePlace) -> Bool {
    (a.season, a.episode) < (b.season, b.episode)
  }

  /// "S2E6", for session labels and file names.
  public var label: String { "S\(season)E\(episode)" }

  /// "S2 · E6", for reading (cards, the pane, Markdown).
  public var display: String { "S\(season) · E\(episode)" }
}

extension ItemRecord {
  var isSeries: Bool { mediaTypeRaw == MediaType.series.rawValue }

  /// A series episode: season and episode both set.
  var episodePlace: EpisodePlace? {
    guard isSeries, let season, let episode, episode > 0 else { return nil }
    return EpisodePlace(season: season, episode: episode)
  }

  var status: ItemStatus {
    if isInProgress { return .inProgress }
    return isStopped ? .stopped : .finished
  }
}

/// Every persistent model, in one place, so the CloudKit compatibility tests check them all.
enum JournalSchema {
  static let models: [any PersistentModel.Type] = [
    ItemRecord.self, FieldRecord.self, TemplateRecord.self, SessionRecord.self,
    SettingsRecord.self, VoiceNoteRecord.self, CollectionRecord.self, SlotRecord.self,
  ]
}

// CloudKit rules (checked by CloudKitCompatibilityTests): every attribute optional or defaulted,
// no unique attributes, every relationship optional, no ordered relationships (use `order`).

@Model
final class ItemRecord {
  var id: UUID = UUID()
  var title: String = ""
  /// `nil` until the media type is known (e.g. an item added from typed text).
  var mediaTypeRaw: String?
  var loggedAt: Date = Date.distantPast
  /// From a lookup (author, host, channel). `nil` for typed items.
  var creator: String?
  var coverURLString: String?
  /// A cover chosen by hand in place of `coverURLString`; it shows on every wall the entry
  /// lights too. `nil`: the entry's own.
  var chosenCoverURLString: String?
  /// The page the cover comes from (an Apple store page, a TVmaze show), linked next to it.
  var coverPageURLString: String?
  var sourceURLString: String?
  /// Source-prefixed ID, e.g. "openlibrary:/works/OL1W".
  var externalID: String?
  /// Estimated minutes to take it in; `nil` when unknown.
  var durationMinutes: Int?
  /// Books: pages. Hours follow from it at the reader's speed (`ReadingTime`).
  var pageCount: Int?
  /// Articles: words. Minutes follow from it at the reader's speed.
  var wordCount: Int?
  /// The length was typed in by hand: never recomputed from pages, words or speed.
  var lengthTypedByHand: Bool = false
  /// Books: `true` fiction, `false` non-fiction, `nil` unknown.
  var isFiction: Bool?
  /// Podcasts: the show's genre.
  var genre: String?
  /// Which lookup pass last ran for this book; a newer pass retries books still missing data.
  var enrichmentVersion: Int = 0
  /// Set by "Later"; the item shows in Saved for later for 7 days.
  var savedForLaterAt: Date?
  /// Still being read or listened to; sessions get logged until it's finished.
  var isInProgress: Bool = false
  /// Given up on (only meaningful while not in progress). See `ItemStatus`.
  var isStopped: Bool = false
  /// Series episodes: which one ("S2 · E6").
  var season: Int?
  var episode: Int?
  /// Tags, one per line (a plain string keeps CloudKit sync simple).
  var tagsRaw: String = ""
  /// The saved rating, 1–5.
  var rating: Int?
  /// The saved reflection fields. Unordered in storage; sort by `FieldRecord.order`.
  @Relationship(deleteRule: .cascade, inverse: \FieldRecord.item)
  var fields: [FieldRecord]? = []

  init(title: String, mediaType: MediaType?, loggedAt: Date) {
    self.title = title
    self.mediaTypeRaw = mediaType?.rawValue
    self.loggedAt = loggedAt
  }
}

@Model
final class FieldRecord {
  var id: UUID = UUID()
  var kindRaw: String = FieldKind.custom.rawValue
  var prompt: String?
  var answer: String = ""
  var order: Int = 0
  var item: ItemRecord?

  init(_ field: ReflectionField, order: Int) {
    self.id = field.id
    self.kindRaw = field.kind.rawValue
    self.prompt = field.prompt
    self.answer = field.answer
    self.order = order
  }
}

/// Journal-wide settings that sync and are backed up. One record; created on first change.
@Model
final class SettingsRecord {
  /// The reader's speed, for books and articles. 238 is the adult average (Brysbaert 2019).
  var readingWordsPerMinute: Int = ReadingTime.averageWordsPerMinute
  /// Media colours that differ from the default ("book=D9A85B,film=6AA6D6").
  var mediaColoursRaw: String = ""

  init() {}
}

/// A collection: a finite set of slots, lit by what's logged. What's lit is
/// never stored here: it follows the journal's entries.
@Model
final class CollectionRecord {
  var id: UUID = UUID()
  /// `CollectionKind`'s raw value.
  var kindRaw: String = ""
  var title: String = ""
  /// The source's ID for the whole collection ("wikidata:Q134798", a podcast's Apple ID).
  var sourceID: String = ""
  var createdAt: Date = Date.distantPast
  /// `WallLayout`'s raw value; `nil` is the grid.
  var layoutRaw: String?
  /// `SlotSort`'s raw value; `nil` is the collection's own order.
  var sortRaw: String?
  /// Its own cover (a show's artwork, a person's photo); `nil` when it has none, or was kept
  /// before collections had covers.
  var coverURLString: String?
  /// A cover chosen by hand in place of its own; `nil`: its own.
  var chosenCoverURLString: String?
  /// Its own review, written once it was finished: a rating, takeaways (JSON array of strings)
  /// and a few lines.
  var reviewRating: Int?
  var reviewTakeawaysJSON: String?
  var reviewText: String = ""
  /// Its own questions, one per line, asked when one of its slots is logged.
  var questionsRaw: String = ""
  /// When the engine last ran again for it (growing collections); `nil` until then.
  var refreshedAt: Date?
  /// When its wall was last opened; the overview shows the latest first. `nil` for one kept
  /// before this was recorded: it counts as opened when it was collected.
  var openedAt: Date?
  /// When a title was last added to it by hand; the newest is the "last used" on top of the
  /// "Add to…" menu. `nil` until then.
  var lastAddedAt: Date?
  /// The slots. Unordered in storage; sort by `SlotRecord.order`.
  @Relationship(deleteRule: .cascade, inverse: \SlotRecord.collection)
  var slots: [SlotRecord]? = []

  init(kind: CollectionKind, title: String, sourceID: String, coverURL: URL?, createdAt: Date) {
    self.kindRaw = kind.rawValue
    self.title = title
    self.sourceID = sourceID
    self.coverURLString = coverURL?.absoluteString
    self.createdAt = createdAt
  }
}

@Model
final class SlotRecord {
  var id: UUID = UUID()
  /// The source's ID of what fills it ("wikidata:Q1", a podcast episode's guid).
  var sourceSlotID: String = ""
  var title: String = ""
  /// The same work's other titles, one per line, for matching entries in any language.
  var otherTitlesRaw: String = ""
  var mediaTypeRaw: String?
  var year: Int?
  /// A series number or season × 1000 + episode; `nil` when the order is by date.
  var place: Double?
  var durationMinutes: Int?
  var urlString: String?
  /// A podcast episode's number.
  var number: Int?
  var coverURLString: String?
  var order: Int = 0
  /// Removed by hand as wrong: off the wall and the count, and never added back by a refresh.
  var isRemoved: Bool = false
  /// Who made it, for a slot added by hand ("Want to"): its entry is logged with it and must
  /// fit it to light the slot. `nil` in collections the engine builds (their name says who).
  var creator: String?
  /// A whole show added by hand: any of its episodes lights it.
  var isShow: Bool = false
  /// A podcast show's RSS feed, for listing its episodes.
  var feedURLString: String?
  var collection: CollectionRecord?

  init(_ slot: CollectionSlot, order: Int) {
    self.sourceSlotID = slot.id
    self.title = slot.title
    self.otherTitlesRaw = slot.otherTitles.joined(separator: "\n")
    self.mediaTypeRaw = slot.mediaType.rawValue
    self.year = slot.year
    self.place = slot.place
    self.durationMinutes = slot.durationMinutes
    self.urlString = slot.url?.absoluteString
    self.number = slot.number
    self.coverURLString = slot.coverURL?.absoluteString
    self.order = order
  }
}
