import Foundation
import SwiftData

/// What adding to or taking out of a collection did, so Undo can take exactly that back.
public struct SlotAddition: Equatable, Sendable {
  public enum Outcome: Equatable, Sendable {
    /// A new slot at the end.
    case added
    /// One removed by hand came back.
    case restored
    /// It was there already: nothing changed.
    case alreadyThere
    /// It was there and was taken out (a ✓ chosen in "Add to…").
    case removed
  }

  public let outcome: Outcome
  /// The collection's name, for "Added to …" ("Want to" is named in the app's language).
  public let collection: String
  public let isWantTo: Bool
  let slotIDs: [UUID]
}

/// What the "Add to…" menu adds: a search result, or an entry from the Library.
public enum AddSubject: Equatable, Sendable {
  case hit(Candidate)
  case entry(UUID)
}

/// A collection as the "Add to…" menu lists it.
public struct AddMenuItem: Identifiable, Equatable, Sendable {
  public let id: UUID
  public let title: String
  public let isWantTo: Bool
  /// It holds the title already: shown with a ✓, and choosing it takes the title out.
  public let holds: Bool
}

extension Journal {
  /// Adds a search result to a collection by hand, grey, after what's there. One already there
  /// (the same source ID, or the same title and medium) stays where it is; one removed by hand
  /// comes back. A whole show is one slot, lit by any episode. A refresh keeps it: the source
  /// doesn't list it, and such slots stay. The collection becomes the last used.
  @discardableResult
  public func addSlot(_ hit: Candidate, to collectionID: UUID) throws -> SlotAddition {
    let collection = try addableRecord(collectionID)
    collection.lastAddedAt = now()
    if let kept = Self.slot(matching: hit, in: collection) {
      let outcome: SlotAddition.Outcome = kept.isRemoved ? .restored : .alreadyThere
      kept.isRemoved = false
      try commit()
      return addition(outcome, in: collection, slots: [kept])
    }
    let slot = SlotRecord(
      CollectionSlot(
        id: hit.id, title: hit.title, mediaType: hit.mediaType, year: hit.year,
        durationMinutes: hit.durationMinutes, url: hit.sourceURL, coverURL: hit.coverURL),
      order: Self.nextOrder(in: collection))
    slot.isShow = hit.isShow
    // A podcast's host; a series has none of its own (its network isn't who made it).
    slot.creator = hit.isPodcastShow ? hit.host : hit.isShow ? nil : hit.creator
    slot.feedURLString = hit.feedURL?.absoluteString
    context.insert(slot)
    slot.collection = collection
    try commit()
    return addition(.added, in: collection, slots: [slot])
  }

  /// The collection a title was last added to by hand; "Want to" until one was.
  public func lastUsedCollection() throws -> UUID {
    let used = try context.fetch(FetchDescriptor<CollectionRecord>())
      .filter { $0.lastAddedAt != nil }
      .max { ($0.lastAddedAt ?? .distantPast) < ($1.lastAddedAt ?? .distantPast) }
    return try used?.id ?? ensureWantTo()
  }

  /// The "Add to…" menu: the last used on top, then "Want to", then the rest by name, each
  /// saying whether it holds the title already.
  public func addTargets(for subject: AddSubject) throws -> [AddMenuItem] {
    _ = changes
    let wantTo = try ensureWantTo()
    let last = try lastUsedCollection()
    let entry = try entryRecord(of: subject)
    let logged = try loggedIndex()
    let targets = try context.fetch(FetchDescriptor<CollectionRecord>())
      .filter { CollectionKind(rawValue: $0.kindRaw) != nil }
      .map { record in
        AddMenuItem(
          id: record.id, title: record.title, isWantTo: record.id == wantTo,
          holds: !held(subject, entry: entry, in: record, logged: logged).isEmpty)
      }
    func rank(_ target: AddMenuItem) -> Int { target.id == last ? 0 : target.isWantTo ? 1 : 2 }
    return targets.sorted {
      rank($0) != rank($1)
        ? rank($0) < rank($1)
        : $0.title.localizedStandardCompare($1.title) == .orderedAscending
    }
  }

  /// What choosing a collection in "Add to…" does: one holding the title has it taken out
  /// (Music's ✓), any other gets it added.
  @discardableResult
  public func toggle(_ subject: AddSubject, in collectionID: UUID) throws -> SlotAddition {
    let collection = try addableRecord(collectionID)
    let entry = try entryRecord(of: subject)
    let held = held(subject, entry: entry, in: collection, logged: try loggedIndex())
    if !held.isEmpty {
      for slot in held { slot.isRemoved = true }
      try commit()
      return addition(.removed, in: collection, slots: held)
    }
    if case .hit(let hit) = subject { return try addSlot(hit, to: collectionID) }
    guard let entry else { throw JournalError.itemNotFound }
    return try add(entry, to: collection)
  }

  /// Takes back what an add or a take-out did.
  public func undo(_ addition: SlotAddition) throws {
    let ids = addition.slotIDs
    let slots = try context.fetch(
      FetchDescriptor<SlotRecord>(predicate: #Predicate { ids.contains($0.id) }))
    switch addition.outcome {
    case .added: slots.forEach(context.delete)
    case .restored: for slot in slots { slot.isRemoved = true }
    case .removed: for slot in slots { slot.isRemoved = false }
    case .alreadyThere: return
    }
    try commit()
  }

  /// Adds a Library entry as a slot it lights at once: kept under the entry's source ID (or its
  /// own), with its title, medium and creator. One taken out before comes back.
  private func add(_ entry: ItemRecord, to collection: CollectionRecord) throws -> SlotAddition {
    collection.lastAddedAt = now()
    let logged = try loggedIndex()
    let kind = CollectionKind(rawValue: collection.kindRaw) ?? .list
    if let removed = (collection.slots ?? []).first(where: { slot in
      logged.entries(for: slot, in: kind, of: collection.title).contains(entry)
    }) {
      removed.isRemoved = false
      try commit()
      return addition(.restored, in: collection, slots: [removed])
    }
    let slot = SlotRecord(
      CollectionSlot(
        id: LoggedIndex.slotID(of: entry), title: entry.title, mediaType: .article,
        place: entry.episodePlace.map(CollectionSlot.place(of:)),
        durationMinutes: entry.durationMinutes,
        url: entry.sourceURLString.flatMap(URL.init(string:)),
        coverURL: entry.coverURLString.flatMap(URL.init(string:))),
      order: Self.nextOrder(in: collection))
    // Its own medium, unknown for some typed entries.
    slot.mediaTypeRaw = entry.mediaTypeRaw
    slot.creator = entry.creator
    context.insert(slot)
    slot.collection = collection
    try commit()
    return addition(.added, in: collection, slots: [slot])
  }

  /// The slots on the wall that hold the subject: for a search result, the one with its ID or
  /// its title and medium; for an entry, those it lights.
  private func held(
    _ subject: AddSubject, entry: ItemRecord?, in collection: CollectionRecord,
    logged: LoggedIndex
  ) -> [SlotRecord] {
    switch subject {
    case .hit(let hit):
      return Self.slot(matching: hit, in: collection).map { $0.isRemoved ? [] : [$0] } ?? []
    case .entry:
      guard let entry, let kind = CollectionKind(rawValue: collection.kindRaw) else { return [] }
      return (collection.slots ?? []).filter { slot in
        !slot.isRemoved
          && logged.entries(for: slot, in: kind, of: collection.title).contains(entry)
      }
    }
  }

  private static func slot(matching hit: Candidate, in collection: CollectionRecord)
    -> SlotRecord?
  {
    let key = TitleKey.of(hit.title)
    return (collection.slots ?? []).first {
      $0.sourceSlotID == hit.id
        || ($0.mediaTypeRaw == hit.mediaType.rawValue && TitleKey.of($0.title) == key)
    }
  }

  private static func nextOrder(in collection: CollectionRecord) -> Int {
    ((collection.slots ?? []).map(\.order).max() ?? -1) + 1
  }

  private func entryRecord(of subject: AddSubject) throws -> ItemRecord? {
    guard case .entry(let id) = subject else { return nil }
    return try itemRecord(id)
  }

  private func addableRecord(_ id: UUID) throws -> CollectionRecord {
    guard let record = try collectionRecord(id: id) else { throw JournalError.itemNotFound }
    return record
  }

  func addition(
    _ outcome: SlotAddition.Outcome, in collection: CollectionRecord, slots: [SlotRecord]
  ) -> SlotAddition {
    SlotAddition(
      outcome: outcome, collection: collection.title,
      isWantTo: collection.sourceID == Self.wantToSourceID, slotIDs: slots.map(\.id))
  }
}
