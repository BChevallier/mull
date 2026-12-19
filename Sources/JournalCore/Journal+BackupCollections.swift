import Foundation
import SwiftData

/// A collection in a backup: all of it, its slots in order, removed ones included.
struct BackupCollection: Codable {
  var id: UUID
  var kind: String
  var title: String
  var sourceID: String
  var createdAt: Date
  var layout: String?
  var sort: String?
  var cover: String?
  var chosenCover: String?
  var reviewRating: Int?
  var reviewTakeaways: String?
  var reviewText: String
  var refreshedAt: Date?
  var openedAt: Date?
  var lastAddedAt: Date?
  /// Its own questions, one per line; missing in backups made before collections had them.
  var questions: String?
  var slots: [BackupSlot]
}

struct BackupSlot: Codable {
  var id: UUID
  var sourceSlotID: String
  var title: String
  var otherTitles: String
  var mediaType: String?
  var year: Int?
  var place: Double?
  var durationMinutes: Int?
  var url: String?
  var number: Int?
  var cover: String?
  var order: Int
  var isRemoved: Bool
  var creator: String?
  var isShow: Bool
  var feedURL: String?
}

extension Journal {
  /// Every collection, oldest first.
  func backupCollections() throws -> [BackupCollection] {
    try context.fetch(
      FetchDescriptor<CollectionRecord>(sortBy: [
        SortDescriptor(\.createdAt), SortDescriptor(\.title),
      ])
    ).map { record in
      BackupCollection(
        id: record.id, kind: record.kindRaw, title: record.title, sourceID: record.sourceID,
        createdAt: record.createdAt, layout: record.layoutRaw, sort: record.sortRaw,
        cover: record.coverURLString, chosenCover: record.chosenCoverURLString,
        reviewRating: record.reviewRating, reviewTakeaways: record.reviewTakeawaysJSON,
        reviewText: record.reviewText, refreshedAt: record.refreshedAt, openedAt: record.openedAt,
        lastAddedAt: record.lastAddedAt, questions: record.questionsRaw,
        slots: (record.slots ?? []).sorted { $0.order < $1.order }.map { slot in
          BackupSlot(
            id: slot.id, sourceSlotID: slot.sourceSlotID, title: slot.title,
            otherTitles: slot.otherTitlesRaw, mediaType: slot.mediaTypeRaw, year: slot.year,
            place: slot.place, durationMinutes: slot.durationMinutes, url: slot.urlString,
            number: slot.number, cover: slot.coverURLString, order: slot.order,
            isRemoved: slot.isRemoved, creator: slot.creator, isShow: slot.isShow,
            feedURL: slot.feedURLString)
        })
    }
  }

  /// Restores collections by id, what's in the backup winning. "Want to" goes into this
  /// journal's own, whatever its id, so there's never a second one. A slot already there (by id,
  /// or by its source's ID) is overwritten; slots added since the backup stay, after it.
  func restoreCollections(_ collections: [BackupCollection]) throws {
    let existing = try context.fetch(FetchDescriptor<CollectionRecord>())
    for entry in collections {
      let record: CollectionRecord
      // By id; else the same source: "Want to", or an author or podcast collected again
      // (another device, a new install) is updated, never doubled. Hand-made lists go by id.
      let isEngine = entry.kind != CollectionKind.list.rawValue
      if let kept = existing.first(where: { $0.id == entry.id })
        ?? existing.first(where: {
          (entry.sourceID == Self.wantToSourceID && $0.sourceID == Self.wantToSourceID)
            || (isEngine && $0.kindRaw == entry.kind
              && Self.sameSource($0.sourceID, entry.sourceID))
        })
      {
        record = kept
      } else {
        record = CollectionRecord(
          kind: CollectionKind(rawValue: entry.kind) ?? .list, title: entry.title,
          sourceID: entry.sourceID, coverURL: nil, createdAt: entry.createdAt)
        record.id = entry.id
        context.insert(record)
      }
      record.kindRaw = entry.kind
      record.title = entry.title
      record.sourceID = entry.sourceID
      record.createdAt = entry.createdAt
      record.layoutRaw = entry.layout
      record.sortRaw = entry.sort
      record.coverURLString = entry.cover
      record.chosenCoverURLString = entry.chosenCover
      record.reviewRating = entry.reviewRating
      record.reviewTakeawaysJSON = entry.reviewTakeaways
      record.reviewText = entry.reviewText
      record.refreshedAt = entry.refreshedAt
      record.openedAt = entry.openedAt
      record.lastAddedAt = entry.lastAddedAt
      if let questions = entry.questions { record.questionsRaw = questions }
      restoreSlots(entry.slots, into: record)
    }
  }

  private func restoreSlots(_ slots: [BackupSlot], into record: CollectionRecord) {
    let kept = (record.slots ?? []).sorted { $0.order < $1.order }
    var restored: [SlotRecord] = []
    for entry in slots {
      let slot: SlotRecord
      if let match = kept.first(where: { $0.id == entry.id })
        ?? kept.first(where: { $0.sourceSlotID == entry.sourceSlotID })
      {
        slot = match
      } else {
        slot = SlotRecord(
          CollectionSlot(id: entry.sourceSlotID, title: entry.title, mediaType: .book),
          order: entry.order)
        slot.id = entry.id
        context.insert(slot)
        slot.collection = record
      }
      slot.sourceSlotID = entry.sourceSlotID
      slot.title = entry.title
      slot.otherTitlesRaw = entry.otherTitles
      slot.mediaTypeRaw = entry.mediaType
      slot.year = entry.year
      slot.place = entry.place
      slot.durationMinutes = entry.durationMinutes
      slot.urlString = entry.url
      slot.number = entry.number
      slot.coverURLString = entry.cover
      slot.isRemoved = entry.isRemoved
      slot.creator = entry.creator
      slot.isShow = entry.isShow
      slot.feedURLString = entry.feedURL
      restored.append(slot)
    }
    let added = kept.filter { slot in !restored.contains { $0 === slot } }
    for (order, slot) in (restored + added).enumerated() { slot.order = order }
  }
}
