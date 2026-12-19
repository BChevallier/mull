import Foundation
import SwiftData

/// What a slot's cover says: a podcast episode's number ("#212"), a TV episode's place
/// ("S2 E6"). The app words it in the reader's language.
public enum SlotBadge: Equatable, Sendable {
  case number(Int)
  case episode(EpisodePlace)
}

/// How a wall shows its slots: covers in a grid, or rows in a list.
public enum WallLayout: String, CaseIterable, Sendable {
  case grid, list
}

/// How a wall's list is sorted. Slots without what's sorted on (not logged, unrated) follow
/// the others, in collection order.
public enum SlotSort: String, CaseIterable, Sendable {
  /// The collection's own order (series order, newest episode first…).
  case collection
  /// Newest first.
  case dateLogged
  /// Highest first.
  case rating
}

/// Which collections the overview shows.
public enum CollectionFilter: Sendable {
  /// Those still in progress (and those with nothing in them).
  case unfinished
  /// Those with every slot logged.
  case finished
}

/// A collection as views see it: its slots in order, each lit or not.
public struct CollectionOverview: Identifiable, Equatable, Sendable {
  public struct Slot: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let mediaType: MediaType?
    public let year: Int?
    public let durationMinutes: Int?
    /// The entry that lights it (the newest, when several match); `nil` while grey.
    public let entryID: UUID?
    /// Its entry is waiting in Saved for later (saved in the last 7 days).
    public let isSavedForLater: Bool
    public let coverURL: URL?
    /// Who to credit for that cover, and where to link: Apple's artwork by its store page (the
    /// slot's own, else the show's), a free source's by its page.
    public let coverCredit: CoverCredit?
    /// Its page at the source (the episode's, the book's).
    public let link: URL?
    /// Written on its cover: a podcast episode's number, a book's or film's place in its series,
    /// a TV episode's place.
    public let badge: SlotBadge?
    /// Its entry has a written takeaway: the slot gets a gold frame.
    public let hasTakeaway: Bool
    /// Its entry's rating, 1–5.
    public let rating: Int?
    /// When its entry was logged; `nil` while grey.
    public let loggedAt: Date?
    /// A whole show added to a list: it isn't logged in one tap, but by picking an episode in
    /// its sheet. `nil` for anything else.
    public let show: Candidate?

    /// Something logged matches it.
    public var isLit: Bool { entryID != nil }
  }

  /// How far along a collection is: in items, and in minutes over the slots whose length is
  /// known (books and slots without one count in items only).
  public struct Progress: Equatable, Sendable {
    public let lit: Int
    public let of: Int
    public let litMinutes: Int
    public let ofMinutes: Int
    /// Slots whose length isn't known.
    public let untimed: Int

    public init(lit: Int, of: Int, litMinutes: Int, ofMinutes: Int, untimed: Int) {
      self.lit = lit
      self.of = of
      self.litMinutes = litMinutes
      self.ofMinutes = ofMinutes
      self.untimed = untimed
    }

    /// Counted in hours: every slot has a length. Otherwise in items.
    public var isByHours: Bool { untimed == 0 && ofMinutes > 0 }

    /// How full the bar is, 0–1: by hours when every slot has a length, else by items.
    public var fraction: Double {
      let (done, all) = isByHours ? (litMinutes, ofMinutes) : (lit, of)
      return all == 0 ? 0 : Double(done) / Double(all)
    }

    /// `fraction` as a whole percentage, rounded down: 100 only once everything is done.
    public var percent: Int { Int((fraction * 100).rounded(.down)) }
  }

  public let id: UUID
  public let kind: CollectionKind
  public let title: String
  /// Its own cover, shown large in its wall's header; `nil` for a plain square.
  public let coverURL: URL?
  /// Who to credit for that cover: a slot's credit when it is that slot's picture.
  public let coverCredit: CoverCredit?
  public let slots: [Slot]
  public let layout: WallLayout
  public let sort: SlotSort
  /// The built-in "Want to": always there, never deleted, never reviewed.
  public let isWantTo: Bool
  /// What was written about it once finished; `nil` when nothing was.
  public var review: CollectionReview?
  /// Its own questions, asked when one of its slots is logged.
  public var questions: [String] = []

  /// Every collection can have its own questions but "Want to".
  public var canHaveQuestions: Bool { !isWantTo }

  /// Made by hand with a name, filled like a playlist: a list that isn't "Want to".
  public var isHandMade: Bool { kind == .list && !isWantTo }

  /// The medium it's drawn in: its kind's, or for a list the one most of its titles share;
  /// `nil` for a list that's empty or evenly mixed.
  public var medium: MediaType? {
    if let medium = kind.mediaType { return medium }
    let counts = Dictionary(grouping: slots.compactMap(\.mediaType), by: { $0 }).mapValues(\.count)
    guard let most = counts.values.max() else { return nil }
    let leaders = counts.filter { $0.value == most }
    return leaders.count == 1 ? leaders.first?.key : nil
  }

  /// Its titles are put in order by hand (hand-made ones and "Want to"); those the engine fills
  /// keep the source's order.
  public var canReorder: Bool { kind == .list }

  /// Every collection can be deleted but "Want to".
  public var canDelete: Bool { !isWantTo }

  /// A review was written: its cover gets a gold frame (kept when the collection grows).
  public var isReviewed: Bool { review != nil }

  /// The review can be written or changed: only while every slot is logged, and never for
  /// "Want to", which is a plan, not something to finish.
  public var canReview: Bool { isFinished && !isWantTo }

  /// The slots as the list shows them, by `sort`.
  public var sortedSlots: [Slot] {
    switch sort {
    case .collection: slots
    case .dateLogged: Self.sorted(slots, by: \.loggedAt, >)
    case .rating: Self.sorted(slots, by: \.rating, >)
    }
  }

  /// Slots with a value first, ordered by it; the rest after, both keeping collection order
  /// among equals.
  private static func sorted<Value>(
    _ slots: [Slot], by value: (Slot) -> Value?, _ isBefore: (Value, Value) -> Bool
  ) -> [Slot] {
    let valued = slots.enumerated().compactMap { index, slot in
      value(slot).map { (index, slot, $0) }
    }
    let ordered = valued.sorted {
      isBefore($0.2, $1.2) || (!isBefore($1.2, $0.2) && $0.0 < $1.0)
    }
    return ordered.map(\.1) + slots.filter { value($0) == nil }
  }

  public var litCount: Int { slots.filter(\.isLit).count }

  /// Every slot is logged (an empty collection isn't finished).
  public var isFinished: Bool { !slots.isEmpty && slots.allSatisfy(\.isLit) }

  public var progress: Progress {
    let lengths = slots.compactMap { slot in slot.durationMinutes.map { (slot.isLit, $0) } }
    return Progress(
      lit: litCount, of: slots.count,
      litMinutes: lengths.filter(\.0).map(\.1).reduce(0, +),
      ofMinutes: lengths.map(\.1).reduce(0, +), untimed: slots.count - lengths.count)
  }
}

extension Journal {
  /// Keeps a collection the engine found, with its slots in their order. Returns its ID; one
  /// already kept from the same source is returned as it is.
  @discardableResult
  public func addCollection(_ found: FoundCollection) throws -> UUID {
    if let kept = try collectionRecord(sourceID: found.sourceID) { return kept.id }
    let record = CollectionRecord(
      kind: found.kind, title: found.title, sourceID: found.sourceID, coverURL: found.coverURL,
      createdAt: now())
    record.refreshedAt = now()
    record.openedAt = now()
    context.insert(record)
    for (order, slot) in found.slots.enumerated() {
      let slotRecord = SlotRecord(slot, order: order)
      context.insert(slotRecord)
      slotRecord.collection = record
    }
    try commit()
    return record.id
  }

  /// Whether a collection from this source is kept already.
  public func hasCollection(sourceID: String) throws -> Bool {
    _ = changes
    return try collectionRecord(sourceID: sourceID) != nil
  }

  private func collectionRecord(sourceID: String) throws -> CollectionRecord? {
    try context.fetch(
      FetchDescriptor<CollectionRecord>(predicate: #Predicate { $0.sourceID == sourceID })
    ).first
  }

  /// Nothing collected yet: no collection but "Want to", and it still empty.
  public func collectionsAreFresh() throws -> Bool {
    try collections().allSatisfy { $0.isWantTo && $0.slots.isEmpty }
  }

  /// Every collection, the last opened first (a new one counts as just opened), with each slot
  /// lit by whatever in the journal matches it. With a filter, only the unfinished or finished.
  public func collections(_ filter: CollectionFilter? = nil) throws -> [CollectionOverview] {
    _ = changes
    let all =
      try derived.collections
      ?? {
        let records = try context.fetch(FetchDescriptor<CollectionRecord>())
          .sorted { ($0.openedAt ?? $0.createdAt) > ($1.openedAt ?? $1.createdAt) }
        let logged = try loggedIndex()
        let all = records.compactMap { overview(of: $0, logged: logged) }
        derived.collections = all
        return all
      }()
    switch filter {
    case nil: return all
    case .unfinished: return all.filter { !$0.isFinished }
    case .finished: return all.filter(\.isFinished)
    }
  }

  /// Records that the collection's wall was opened now: it moves to the top of the overview.
  public func markOpened(_ id: UUID) throws {
    try collectionRecord(id: id)?.openedAt = now()
    try commit()
  }

  /// One collection, as its wall shows it; `nil` once deleted.
  public func collection(_ id: UUID) throws -> CollectionOverview? {
    _ = changes
    if let kept = derived.collection[id] { return kept }
    if let all = derived.collections { return all.first { $0.id == id } }
    let found = try context.fetch(
      FetchDescriptor<CollectionRecord>(predicate: #Predicate { $0.id == id })
    ).first
    let wall = try found.flatMap { overview(of: $0, logged: try loggedIndex()) }
    derived.collection[id] = .some(wall)
    return wall
  }

  /// Logs a grey slot as finished, with one tap: an episode of its show, a book by its author,
  /// with the slot's length and link. A lit slot keeps the entry it has.
  @discardableResult
  public func logSlot(_ slotID: UUID) throws -> LoggedItem {
    guard
      let slot = try context.fetch(
        FetchDescriptor<SlotRecord>(predicate: #Predicate { $0.id == slotID })
      ).first,
      let collection = slot.collection, let kind = CollectionKind(rawValue: collection.kindRaw)
    else { throw JournalError.itemNotFound }
    if let entry = try loggedIndex().entry(for: slot, in: kind, of: collection.title) {
      return LoggedItem(entry)
    }
    let entry = try logFreshSlot(slot, in: collection, kind: kind)
    try ask(collection.questions, on: entry.id)
    return entry
  }

  /// A new entry for a grey slot.
  private func logFreshSlot(
    _ slot: SlotRecord, in collection: CollectionRecord, kind: CollectionKind
  ) throws -> LoggedItem {
    // A whole show isn't an entry: one of its episodes is picked in its sheet.
    guard !slot.isShow else { throw JournalError.wholeShow }
    guard let mediaType = slot.mediaTypeRaw.flatMap(MediaType.init) ?? kind.mediaType else {
      throw JournalError.itemNotFound
    }
    let url = slot.urlString.flatMap(URL.init(string:))
    if mediaType == .series {
      // An episode: a whole series isn't an entry. A show's wall is the show; a hand-made list
      // ("Want to") mixes shows, so its slot names its own.
      let isList = kind == .list
      let showName = isList ? slot.creator : collection.title
      let entry: LoggedItem
      if let place = slot.place {
        let episode = TVEpisode(
          id: nil, place: CollectionSlot.episode(at: place), name: slot.title,
          runtimeMinutes: slot.durationMinutes, url: url)
        let show = Candidate(
          title: showName ?? slot.title, creator: showName, mediaType: .series, year: nil,
          coverURL: slot.coverURL, sourceURL: nil,
          externalID: isList ? nil : collection.sourceID)
        entry = try logEpisode(episode, of: show)
      } else {
        entry = try logItem(title: slot.title, mediaType: .series)
      }
      let record = try itemRecord(entry.id)
      record.creator = showName
      record.durationMinutes = record.durationMinutes ?? slot.durationMinutes
      // The slot's own ID, so it lights by ID whatever the episode is called.
      record.externalID = slot.sourceSlotID
      try commit()
      return LoggedItem(record)
    }
    let entry = try logItem(
      Candidate(
        title: slot.title,
        creator: kind.hasOneCreator && !slot.isAddedByHand ? collection.title : slot.creator,
        mediaType: mediaType, year: slot.year,
        coverURL: slot.coverURL, sourceURL: url,
        externalID: slot.sourceSlotID,
        durationMinutes: slot.durationMinutes))
    guard let page = Self.applePodcastsPage(of: collection) else { return entry }
    let record = try itemRecord(entry.id)
    guard record.needsStorePageForCover else { return entry }
    record.coverPageURLString = page.absoluteString
    try commit()
    return LoggedItem(record)
  }

  /// Gives entries logged from a podcast's wall before they got one the show's Apple Podcasts
  /// page, so the credit under Apple's artwork links somewhere. Nothing asked from the network.
  public func linkApplePodcastsPages() throws {
    let logged = try loggedIndex()
    var changed = false
    for collection in try context.fetch(FetchDescriptor<CollectionRecord>()) {
      guard let page = Self.applePodcastsPage(of: collection) else { continue }
      for slot in collection.slots ?? [] {
        for entry in logged.entries(for: slot, in: .podcast, of: collection.title)
        where entry.needsStorePageForCover {
          entry.coverPageURLString = page.absoluteString
          changed = true
        }
      }
    }
    if changed { try commit() }
  }

  /// A podcast collection's show page on Apple Podcasts; `nil` for other kinds, or a show not
  /// from Apple.
  private static func applePodcastsPage(of collection: CollectionRecord) -> URL? {
    guard collection.kindRaw == CollectionKind.podcast.rawValue else { return nil }
    return applePodcastsPage(ofShow: collection.sourceID)
  }

  /// A show's page on Apple Podcasts from its source ID ("itunes-show:…"); `nil` for any other.
  private static func applePodcastsPage(ofShow sourceID: String?) -> URL? {
    guard let id = sourceID.flatMap(SourceID.itunesShow.value(in:)) else { return nil }
    return URL(string: "https://podcasts.apple.com/podcast/id\(id)")
  }

  /// The credit for a picture on a collection: Apple's by the first store page among `pages`,
  /// a free source's by its own page.
  private static func credit(for cover: URL?, mediaType: MediaType?, pages: [URL?]) -> CoverCredit?
  {
    CoverCredit.forApplePicture(cover, mediaType: mediaType, pages: pages)
      ?? CoverCredit.forPicture(cover, page: pages.first ?? nil)
  }

  /// Kept until the next change: building it is most of a collection's cost.
  func loggedIndex() throws -> LoggedIndex {
    if let kept = derived.logged { return kept }
    let index = LoggedIndex(
      try context.fetch(FetchDescriptor<ItemRecord>()), savedSince: savedForLaterCutoff)
    derived.logged = index
    return index
  }

  /// A numbered podcast episode's or series entry's number, a TV episode's place. A podcast
  /// episode numbered within its season has its season and episode too.
  private static func badge(of slot: SlotRecord) -> SlotBadge? {
    if let number = slot.number { return .number(number) }
    let seasoned = [MediaType.series.rawValue, MediaType.podcastEpisode.rawValue]
    guard let place = slot.place, seasoned.contains(slot.mediaTypeRaw ?? "") else { return nil }
    return .episode(CollectionSlot.episode(at: place))
  }

  /// A kind this version doesn't know (written by a newer one) isn't shown.
  private func overview(of record: CollectionRecord, logged: LoggedIndex) -> CollectionOverview? {
    guard let kind = CollectionKind(rawValue: record.kindRaw) else { return nil }
    let showPage = Self.applePodcastsPage(of: record)
    let slots = (record.slots ?? []).filter { !$0.isRemoved }.sorted { $0.order < $1.order }
      .map { slot in
        let entries = logged.entries(for: slot, in: kind, of: record.title)
        let mediaType = slot.mediaTypeRaw.flatMap(MediaType.init)
        let link = slot.urlString.flatMap(URL.init(string:))
        // A cover chosen on the entry brings the entry's credit.
        let credit =
          entries.first?.chosenCoverURL != nil
          ? entries.first?.coverCredit
          : Self.credit(
            for: slot.coverURL, mediaType: mediaType,
            pages: [link, Self.applePodcastsPage(ofShow: slot.sourceSlotID), showPage])
        return CollectionOverview.Slot(
          id: slot.id, title: slot.title, mediaType: mediaType,
          year: slot.year, durationMinutes: slot.durationMinutes, entryID: entries.first?.id,
          isSavedForLater: entries.contains(where: logged.isSavedForLater),
          coverURL: entries.first?.chosenCoverURL ?? slot.coverURL, coverCredit: credit,
          link: link, badge: Self.badge(of: slot),
          hasTakeaway: entries.first.map(LoggedIndex.hasTakeaway) ?? false,
          rating: entries.first?.rating, loggedAt: entries.first?.loggedAt,
          show: Self.show(of: slot))
      }
    let cover = Self.cover(of: record, kind: kind, slots: slots)
    let medium = kind.mediaType ?? slots.first { $0.coverURL == cover }?.mediaType
    let coverCredit =
      slots.first { $0.coverURL != nil && $0.coverURL == cover }?.coverCredit
      ?? Self.credit(for: cover, mediaType: medium, pages: [showPage])
    return CollectionOverview(
      id: record.id, kind: kind, title: record.title,
      coverURL: cover, coverCredit: coverCredit, slots: slots,
      layout: record.layoutRaw.flatMap(WallLayout.init) ?? .grid,
      sort: record.sortRaw.flatMap(SlotSort.init) ?? .collection,
      isWantTo: record.sourceID == Self.wantToSourceID, review: record.review,
      questions: record.questions)
  }

  /// A show slot as the search hit it was added from, for its sheet.
  private static func show(of slot: SlotRecord) -> Candidate? {
    guard slot.isShow, let mediaType = slot.mediaTypeRaw.flatMap(MediaType.init) else {
      return nil
    }
    let isPodcast = mediaType == .podcastEpisode
    return Candidate(
      title: slot.title, creator: isPodcast ? slot.title : slot.creator, mediaType: mediaType,
      year: slot.year, coverURL: slot.coverURL,
      sourceURL: slot.urlString.flatMap(URL.init(string:)), externalID: slot.sourceSlotID,
      isPodcastShow: isPodcast, feedURL: slot.feedURLString.flatMap(URL.init(string:)),
      host: isPodcast ? slot.creator : nil)
  }

  /// The collection's cover: one chosen by hand, else its own. One kept before collections had
  /// covers shows its first slot's that has one (a show's artwork, a series' first book); a
  /// person's or a list's, none: one of their works isn't them, and a list has none until one
  /// is chosen.
  private static func cover(
    of record: CollectionRecord, kind: CollectionKind, slots: [CollectionOverview.Slot]
  ) -> URL? {
    if let chosen = record.chosenCoverURLString { return URL(string: chosen) }
    if let stored = record.coverURLString { return URL(string: stored) }
    guard ![.author, .director, .list].contains(kind) else { return nil }
    return slots.lazy.compactMap(\.coverURL).first
  }

  /// Shows a collection's wall as a grid or a list, from now on.
  public func setLayout(_ layout: WallLayout, of id: UUID) throws {
    try collectionRecord(id: id)?.layoutRaw = layout == .grid ? nil : layout.rawValue
    try commit()
  }

  /// Sorts a collection's list this way, from now on.
  public func setSort(_ sort: SlotSort, of id: UUID) throws {
    try collectionRecord(id: id)?.sortRaw = sort == .collection ? nil : sort.rawValue
    try commit()
  }

  func collectionRecord(id: UUID) throws -> CollectionRecord? {
    try context.fetch(FetchDescriptor<CollectionRecord>(predicate: #Predicate { $0.id == id }))
      .first
  }

  /// Takes a title out of its collection: off the wall and the count for good (a refresh
  /// doesn't bring it back). It keeps its place, so `undo` puts it back where it was. Its entry,
  /// if logged, is never touched.
  @discardableResult
  public func removeSlot(_ slotID: UUID) throws -> SlotAddition {
    guard let slot = try slotRecord(slotID), let collection = slot.collection else {
      throw JournalError.itemNotFound
    }
    slot.isRemoved = true
    try commit()
    return addition(.removed, in: collection, slots: [slot])
  }

  /// Moves a title of a hand-made collection (or "Want to") before another, or to the end
  /// (`before` is `nil`): its new "Collection order". Titles taken out keep their place among
  /// the others, for Undo.
  public func moveSlot(_ slotID: UUID, before targetID: UUID?) throws {
    guard let moving = try slotRecord(slotID), let collection = moving.collection else {
      throw JournalError.itemNotFound
    }
    guard collection.kindRaw == CollectionKind.list.rawValue else {
      throw JournalError.cannotReorder
    }
    var ordered = (collection.slots ?? []).sorted { $0.order < $1.order }
    ordered.removeAll { $0.id == slotID }
    let index = targetID.flatMap { id in ordered.firstIndex { $0.id == id } } ?? ordered.count
    ordered.insert(moving, at: index)
    for (order, slot) in ordered.enumerated() { slot.order = order }
    try commit()
  }

  /// Moves a title dropped on another into that one's place: after it when it came from above,
  /// before it when it came from below.
  public func moveSlot(_ slotID: UUID, onto targetID: UUID) throws {
    guard slotID != targetID, let target = try slotRecord(targetID) else { return }
    let ordered = (target.collection?.slots ?? []).sorted { $0.order < $1.order }
    guard let from = ordered.firstIndex(where: { $0.id == slotID }),
      let to = ordered.firstIndex(where: { $0.id == targetID })
    else { throw JournalError.itemNotFound }
    let after = to + 1 < ordered.count ? ordered[to + 1].id : nil
    try moveSlot(slotID, before: from < to ? after : targetID)
  }

  private func slotRecord(_ id: UUID) throws -> SlotRecord? {
    try context.fetch(FetchDescriptor<SlotRecord>(predicate: #Predicate { $0.id == id })).first
  }

  /// Removes the collection and its slots. Entries are never touched. "Want to" can't be.
  public func deleteCollection(_ id: UUID) throws {
    let found = try context.fetch(
      FetchDescriptor<CollectionRecord>(predicate: #Predicate { $0.id == id }))
    guard !found.contains(where: { $0.sourceID == Self.wantToSourceID }) else {
      throw JournalError.cannotDeleteWantTo
    }
    found.forEach(context.delete)
    try commit()
  }
}

/// The journal's entries, indexed once for matching every slot of every collection: by the
/// source's ID first, then by title in any of the slot's languages, the same medium and a
/// creator that fits the collection.
struct LoggedIndex {
  private var byID: [String: [ItemRecord]] = [:]
  private var byTitle: [String: [ItemRecord]] = [:]
  /// By the creator's title key: a show's episodes are by the show.
  private var byCreator: [String: [ItemRecord]] = [:]
  private let savedSince: Date

  /// Newest first, so a slot several entries match is lit by the latest.
  init(_ records: [ItemRecord], savedSince: Date) {
    self.savedSince = savedSince
    for record in records.sorted(by: { $0.loggedAt > $1.loggedAt }) {
      // Its source's ID; one without (typed by hand) under its own, for slots made from it.
      byID[Self.slotID(of: record), default: []].append(record)
      for key in WikidataWorks.lookupKeys(record.title) {
        byTitle[key, default: []].append(record)
      }
      if let creator = record.creator {
        byCreator[TitleKey.of(creator), default: []].append(record)
      }
    }
  }

  /// The entry that lights the slot, if any: the newest that matches.
  func entry(for slot: SlotRecord, in kind: CollectionKind, of collection: String)
    -> ItemRecord?
  {
    entries(for: slot, in: kind, of: collection).first
  }

  /// Every entry that matches the slot: those with its source ID first, then those with its
  /// title, medium, a creator that fits and, for a podcast episode, about its length (a
  /// recurring "Mailbag" is another episode); newest first within each.
  func entries(for slot: SlotRecord, in kind: CollectionKind, of collection: String)
    -> [ItemRecord]
  {
    let titles = [slot.title] + slot.otherTitlesRaw.split(separator: "\n").map(String.init)
    // A show added by hand: any of its episodes, all by the show.
    let episodes = slot.isShow ? byCreator[TitleKey.of(slot.title)] ?? [] : []
    let byTitles = (Set(titles.flatMap(TitleKey.variants)).flatMap { byTitle[$0] ?? [] } + episodes)
      .filter { record in
        record.mediaTypeRaw == slot.mediaTypeRaw
          && CollectionSlot.lengthsAgree(
            record.durationMinutes, slot.durationMinutes,
            mediaType: slot.mediaTypeRaw.flatMap(MediaType.init))
          && (kind == .list || slot.isAddedByHand
            ? Self.fits(creator: record.creator, slotCreator: slot.creator, isShow: slot.isShow)
            : Self.fits(creator: record.creator, kind: kind, collection: collection))
      }
    // By ID first, newest first within each.
    var seen = Set<PersistentIdentifier>()
    return ((byID[slot.sourceSlotID] ?? []) + byTitles.sorted { $0.loggedAt > $1.loggedAt })
      .filter { seen.insert($0.persistentModelID).inserted }
  }

  /// The source ID a slot made from this entry is kept under: its own source's, else one
  /// naming the entry.
  static func slotID(of entry: ItemRecord) -> String {
    entry.externalID ?? "mull-entry:\(entry.id.uuidString)"
  }

  static func hasTakeaway(_ entry: ItemRecord) -> Bool {
    (entry.fields ?? []).contains {
      $0.kindRaw == FieldKind.takeaway.rawValue
        && !$0.answer.isBlank
    }
  }

  func isSavedForLater(_ entry: ItemRecord) -> Bool {
    entry.savedForLaterAt.map { $0 > savedSince } ?? false
  }

  /// Whether an entry's creator can be this collection's: a show's episodes are by that show,
  /// an author's books by the author (a name in another script can't be compared, so it fits).
  /// An entry without a creator (typed by hand) and a series of books or films, which has no
  /// one creator, are matched by title and medium alone.
  static func fits(creator: String?, kind: CollectionKind, collection: String) -> Bool {
    let by = TitleKey.of(creator ?? "")
    guard !by.isEmpty else { return true }
    switch kind {
    case .podcast, .series:
      return by == TitleKey.of(collection)
    case .author, .director:
      guard creator?.isLatin ?? true else { return true }
      guard let surname = TextMatch.surname(of: collection) else { return true }
      return TextMatch.names(creator ?? "", surname: surname)
    case .bookSeries, .filmSeries, .list:
      return true
    }
  }

  /// Whether an entry's creator can be that of a slot added by hand: the same person (by
  /// surname, as for an author), or for a show, by the show (checked by the index already).
  /// Either one unknown fits.
  static func fits(creator: String?, slotCreator: String?, isShow: Bool) -> Bool {
    guard !isShow, let creator, let slotCreator, creator.isLatin, slotCreator.isLatin,
      let surname = TextMatch.surname(of: slotCreator)
    else { return true }
    return TextMatch.names(creator, surname: surname)
  }

}

extension SlotRecord {
  var coverURL: URL? { coverURLString.flatMap(URL.init(string:)) }
  /// Added from a search result, not found by the engine: only those carry their own creator
  /// or are a whole show. Its own creator, not the collection's name, says what lights it.
  var isAddedByHand: Bool { creator != nil || isShow }
}
