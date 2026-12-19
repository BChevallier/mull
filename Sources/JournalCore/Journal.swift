import Foundation
import Observation
import SwiftData

public enum JournalError: Error, Equatable {
  case emptyTitle
  case appGroupUnavailable(String)
  case itemNotFound
  case invalidRating
  case invalidEpisode
  case unsupportedBackupVersion(Int)
  /// A backup from mull 1: mull 2 starts fresh.
  case backupFromMull1
  /// A whole podcast or series was logged as one entry (v1's Whole show).
  case wholeShow
  /// A picture chosen as a cover couldn't be read as an image.
  case notAnImage
  /// A collection is reviewed only once every slot is logged.
  case collectionNotFinished
  /// "Want to" is built in: it can't be deleted.
  case cannotDeleteWantTo
  /// "Want to" is built in: its name is the app's.
  case cannotChangeWantTo
  /// A collection the engine fills keeps its source's order: it isn't reordered by hand.
  case cannotReorder
}

/// A logged item as views see it: a plain value, so no SwiftData type leaks out of the module.
public struct LoggedItem: Identifiable, Equatable, Hashable, Sendable {
  public let id: UUID
  public let title: String
  public let mediaType: MediaType?
  public let loggedAt: Date
  /// The saved rating, 1–5.
  public let rating: Int?
  public let creator: String?
  public let coverURL: URL?
  public let durationMinutes: Int?
  public let isInProgress: Bool
  public let tags: [String]
  public var pageCount: Int? = nil
  public var wordCount: Int? = nil
  public var isFiction: Bool? = nil
  public var genre: String? = nil
  public var status: ItemStatus = .finished
  /// Series episodes: which one.
  public var episode: EpisodePlace? = nil
  /// Whose cover this is and where to link it, when the source asks for a link.
  public var coverCredit: CoverCredit? = nil
  /// The page of the thing itself (the article, video or episode), when known.
  public var link: URL? = nil

  /// Articles, videos and episodes link back to what they are; books and films link to a
  /// catalogue page, so they don't.
  public var showsLink: Bool {
    // The cover credit already links there ("View in Apple Podcasts"): once is enough.
    guard let link, link != coverCredit?.url else { return false }
    switch mediaType {
    case .article, .video, .podcastEpisode: return true
    case .series: return episode != nil
    case .book, .film, nil: return false
    }
  }

  /// The link's site, as the pane names it ("paulgraham.com").
  public var linkSite: String? {
    guard let link else { return nil }
    let host = link.host() ?? link.absoluteString
    return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
  }

  /// The creator to show next to the title; `nil` when it only repeats it (a series).
  public var byline: String? { creator == title ? nil : creator }

  /// A Series entry that isn't an episode yet (typed, or a show TVmaze doesn't know): the pane
  /// asks for its show, season and episode.
  public var needsEpisode: Bool { mediaType == .series && episode == nil }

  /// A series episode's place: "S2 · E6".
  public var place: String? { episode?.display }
}

/// All of mull's behaviour. Views call it and render what it returns; they hold no logic.
@MainActor
@Observable
public final class Journal {
  @ObservationIgnored private let container: ModelContainer
  @ObservationIgnored private(set) var context: ModelContext
  @ObservationIgnored let now: @Sendable () -> Date
  /// Decides where a "day" starts, e.g. for the daily "From the past" picks.
  @ObservationIgnored let calendar: Calendar
  /// Bumped on every change. Reading it in queries lets SwiftUI views refresh automatically.
  var changes = 0
  /// Bumped instead of `changes` when only what's written in a reflection changed (each
  /// keystroke saves): only queries showing that text read it, so typing doesn't redraw the
  /// Library and the walls, which are worked out from the whole journal.
  var textChanges = 0
  /// Goes up whenever the journal changes, except for a reflection's text being typed: a view
  /// watches it to re-read what it holds a copy of.
  public var storeVersion: Int { changes }
  /// Results worked out for views, kept until the next change (`derived`).
  @ObservationIgnored let derivedCache = DerivedCache()
  /// Pictures of one's own chosen as covers: next to the store (kept, unlike the cover cache),
  /// a fresh temporary folder for an in-memory journal.
  @ObservationIgnored public let ownCoversFolder: URL
  /// The startup work, once started (`onceAtLaunch`), so it isn't started again.
  @ObservationIgnored var launchWork: Task<Void, Never>?

  /// `iCloudContainer`: sync through it (the app only: one process syncs, extensions read the
  /// same store); `nil` keeps the journal on the device.
  public init(
    location: StoreLocation,
    iCloudContainer: String? = nil,
    now: @escaping @Sendable () -> Date = { Date() },
    calendar: Calendar = .current
  ) throws {
    let schema = Schema(JournalSchema.models)
    container = try ModelContainer(
      for: schema,
      configurations: [
        try location.configuration(schema: schema, iCloudContainer: iCloudContainer)
      ])
    context = ModelContext(container)
    self.now = now
    self.calendar = calendar
    ownCoversFolder =
      location == .inMemory
      ? FileManager.default.temporaryDirectory.appending(path: "mull-covers-\(UUID().uuidString)")
      : try location.storeURL().deletingLastPathComponent().appending(path: "Chosen Covers")
  }

  /// Re-reads the store, for changes written by another process (the Safari extension).
  /// Everything here is saved as it happens, so a fresh context loses nothing.
  public func refresh() {
    context = ModelContext(container)
    changes += 1
  }

  // MARK: Items

  /// Logs a finished item, with the default reflection fields ready to fill in. The media type
  /// is `nil` for typed text until a lookup or the user sets it.
  @discardableResult
  public func logItem(title: String, mediaType: MediaType? = nil) throws -> LoggedItem {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw JournalError.emptyTitle }
    let record = ItemRecord(title: trimmed, mediaType: mediaType, loggedAt: now())
    // A Series entry typed by hand is an episode-to-be: it asks one line, like any episode.
    let fields = mediaType == .series ? try episodeFields() : try templateFields(for: mediaType)
    if mediaType == .series {
      record.creator = trimmed  // until its show is set (the pane asks)
    }
    context.insert(record)
    replaceFields(of: record, with: Reflection(fields: fields))
    try commit()
    return LoggedItem(record)
  }

  /// Logs a search hit as a finished item, keeping its creator, cover and source. A whole show
  /// (a podcast or a series) isn't an entry: one of its episodes is, or the show is collected.
  @discardableResult
  public func logItem(_ candidate: Candidate) throws -> LoggedItem {
    guard !candidate.isShow else { throw JournalError.wholeShow }
    let item = try logItem(title: candidate.title, mediaType: candidate.mediaType)
    let record = try itemRecord(item.id)
    record.creator = candidate.creator
    record.coverURLString = candidate.coverURL?.absoluteString
    if candidate.coverURL != nil { record.coverPageURLString = candidate.sourceURL?.absoluteString }
    record.sourceURLString = candidate.sourceURL?.absoluteString
    record.externalID = candidate.externalID
    record.durationMinutes = candidate.durationMinutes
    record.pageCount = candidate.pageCount
    record.wordCount = candidate.wordCount
    record.isFiction = candidate.isFiction
    record.genre = candidate.genre
    try recomputeLength(of: record)
    try commit()
    return LoggedItem(record)
  }

  /// One entry by its ID; `nil` once deleted.
  public func item(_ id: UUID) throws -> LoggedItem? {
    _ = changes
    return (try? itemRecord(id)).map(LoggedItem.init)
  }

  /// All items, newest first, optionally only one media type.
  public func items(mediaType: MediaType? = nil) throws -> [LoggedItem] {
    _ = changes
    if let kept = derived.items[mediaType] { return kept }
    var newestFirst = FetchDescriptor<ItemRecord>(
      sortBy: [SortDescriptor(\.loggedAt, order: .reverse)])
    if let raw = mediaType?.rawValue {
      newestFirst.predicate = #Predicate { $0.mediaTypeRaw == raw }
    }
    let items = try context.fetch(newestFirst).map(LoggedItem.init)
    derived.items[mediaType] = items
    return items
  }

  // MARK: Reflection

  /// The reflection as last saved.
  public func savedReflection(for itemID: UUID) throws -> Reflection {
    _ = changes
    _ = textChanges
    return savedReflection(of: try itemRecord(itemID))
  }

  private func savedReflection(of item: ItemRecord) -> Reflection {
    let fields = (item.fields ?? []).sorted { $0.order < $1.order }.map(ReflectionField.init)
    return Reflection(rating: item.rating, fields: fields, tags: item.tags)
  }

  /// Writes the reflection to the journal. Returns true when this save gave the entry its
  /// first written answer (a rating alone doesn't count), so the app can reward it once.
  @discardableResult
  public func saveReflection(_ reflection: Reflection, for itemID: UUID) throws -> Bool {
    if let rating = reflection.rating, !Reflection.ratingRange.contains(rating) {
      throw JournalError.invalidRating
    }
    let item = try itemRecord(itemID)
    let saved = savedReflection(of: item)
    let justReflected = !Self.hasWriting(saved) && Self.hasWriting(reflection)
    let before = Self.shape(of: saved, savedForLater: item.savedForLaterAt)
    item.rating = reflection.rating
    item.tags = try normalisedTags(reflection.tags)
    item.savedForLaterAt = nil  // reflected on, so no longer waiting
    replaceFields(of: item, with: reflection)
    if Self.shape(of: savedReflection(of: item), savedForLater: nil) == before {
      try context.save()
      textChanges += 1
    } else {
      try commit()
    }
    return justReflected
  }

  private static func hasWriting(_ reflection: Reflection) -> Bool {
    reflection.fields.contains {
      !$0.answer.isBlank
    }
  }

  /// What views other than the text's own show of a reflection: its rating, tags, fields and
  /// which have something written (a takeaway's gold frame), not the words themselves.
  private struct ReflectionShape: Equatable {
    let rating: Int?
    let tags: [String]
    let fields: [String]
    let savedForLater: Bool
  }

  private static func shape(of reflection: Reflection, savedForLater: Date?) -> ReflectionShape {
    ReflectionShape(
      rating: reflection.rating, tags: reflection.tags,
      fields: reflection.fields.map { field in
        let written = !field.answer.isBlank
        return "\(field.id) \(field.kind) \(field.prompt ?? "") \(written)"
      },
      savedForLater: savedForLater != nil)
  }

  // MARK: Private

  func commit() throws {
    try context.save()
    changes += 1
  }

  func itemRecord(_ id: UUID) throws -> ItemRecord {
    var descriptor = FetchDescriptor<ItemRecord>(predicate: #Predicate { $0.id == id })
    descriptor.fetchLimit = 1
    guard let item = try context.fetch(descriptor).first else { throw JournalError.itemNotFound }
    return item
  }

  func replaceFields(of item: ItemRecord, with reflection: Reflection) {
    for old in item.fields ?? [] { context.delete(old) }
    item.fields = reflection.fields.enumerated().map { index, field in
      FieldRecord(field, order: index)
    }
  }
}

extension ItemRecord {
  /// The page of the thing itself. A series entry's source is the show's page unless TVmaze
  /// gave the episode's own (a logged episode), so other series entries have none.
  var ownPage: URL? {
    if isSeries, externalID?.hasPrefix(SourceID.tvmazeEpisode.prefix) != true { return nil }
    return sourceURLString.flatMap(URL.init(string:))
  }
}

extension LoggedItem {
  init(_ record: ItemRecord) {
    self.init(
      id: record.id,
      title: record.title,
      mediaType: record.mediaTypeRaw.flatMap(MediaType.init(rawValue:)),
      loggedAt: record.loggedAt,
      rating: record.rating,
      creator: record.creator,
      coverURL: record.coverURL,
      // Capped so a huge length saved by an older version can't overflow totals.
      durationMinutes: record.durationMinutes.map { min($0, ReadingTime.maximumMinutes) },
      isInProgress: record.isInProgress,
      tags: record.tags,
      pageCount: record.pageCount,
      wordCount: record.wordCount,
      isFiction: record.isFiction,
      genre: record.genre,
      status: record.status,
      episode: record.episodePlace,
      coverCredit: record.coverCredit,
      link: record.ownPage)
  }
}

extension ReflectionField {
  init(_ record: FieldRecord) {
    self.init(
      id: record.id,
      kind: FieldKind(rawValue: record.kindRaw) ?? .custom,
      prompt: record.prompt,
      answer: record.answer)
  }
}
