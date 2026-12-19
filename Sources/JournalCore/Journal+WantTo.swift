import Foundation
import SwiftData

extension Journal {
  /// The source ID "Want to" is kept under: there is only ever one.
  static let wantToSourceID = "mull:want-to"

  /// Makes "Want to" if it isn't there yet, empty and without a cover. Returns its ID.
  @discardableResult
  public func ensureWantTo() throws -> UUID {
    try wantToRecord().id
  }

  /// Adds a search result to "Want to" (`addSlot`).
  @discardableResult
  public func addToWantTo(_ hit: Candidate) throws -> SlotAddition {
    try addSlot(hit, to: try wantToRecord().id)
  }

  private func wantToRecord() throws -> CollectionRecord {
    let id = Self.wantToSourceID
    let all = try context.fetch(
      FetchDescriptor<CollectionRecord>(
        predicate: #Predicate { $0.sourceID == id }, sortBy: [SortDescriptor(\.createdAt)]))
    if let kept = all.first {
      if all.count > 1 { try merge(all.dropFirst(), into: kept) }
      return kept
    }
    let record = CollectionRecord(
      kind: .list, title: "Want to", sourceID: id, coverURL: nil, createdAt: now())
    record.openedAt = now()
    context.insert(record)
    try commit()
    return record
  }

  /// Two devices each made a "Want to" before they first synced: the later ones go into the
  /// oldest, their slots after its own, each title once (by its source's ID).
  private func merge(_ others: ArraySlice<CollectionRecord>, into kept: CollectionRecord) throws {
    var slots = (kept.slots ?? []).sorted { $0.order < $1.order }
    var known = Set(slots.map(\.sourceSlotID))
    for other in others {
      for slot in (other.slots ?? []).sorted(by: { $0.order < $1.order }) {
        if known.insert(slot.sourceSlotID).inserted {
          slot.collection = kept
          slots.append(slot)
        } else {
          context.delete(slot)
        }
      }
      kept.lastAddedAt = [kept.lastAddedAt, other.lastAddedAt].compactMap { $0 }.max()
      context.delete(other)
    }
    for (order, slot) in slots.enumerated() { slot.order = order }
    try commit()
  }
}
