import Foundation
import SwiftData

extension Journal {
  /// How long a collection stays fresh: a show's episodes come weekly or daily; a person's
  /// works and a series' entries change rarely (and cost many requests).
  static func refreshInterval(of kind: CollectionKind) -> TimeInterval {
    switch kind {
    case .podcast, .series: 24 * 3600
    case .author, .director, .bookSeries, .filmSeries: 7 * 24 * 3600
    case .list: .infinity
    }
  }

  /// When the engine's rules last changed in a way kept slots should follow (how podcast
  /// episodes are numbered). A collection refreshed before it is due straight away. Move it
  /// forward with such a change.
  static let collectionRulesChanged = ISO8601DateFormatter().date(from: "2026-12-03T09:45:00Z")!

  /// Whether a collection refreshed at `refreshedAt` (`nil`: never) is due now.
  /// A list, filled by hand, never is.
  func isDue(refreshedAt: Date?, kind: CollectionKind) -> Bool {
    guard kind != .list else { return false }
    guard let refreshedAt, refreshedAt >= Self.collectionRulesChanged else { return true }
    return now().timeIntervalSince(refreshedAt) >= Self.refreshInterval(of: kind)
  }

  /// Runs the engine again for each collection due (`isDue`), one at a time: new
  /// slots are added grey, slots already there take what the source now says (cover, number,
  /// length, link), a slot removed by hand stays removed, and one the source no longer lists
  /// stays where it was. Offline, a source down, or nothing found: nothing changes, and it's
  /// tried again next time.
  public func refreshCollections(using engine: CollectionEngine) async {
    let records = (try? context.fetch(FetchDescriptor<CollectionRecord>())) ?? []
    let due = records.compactMap { record -> (UUID, CollectionOffer)? in
      guard let kind = CollectionKind(rawValue: record.kindRaw),
        isDue(refreshedAt: record.refreshedAt, kind: kind)
      else { return nil }
      return (
        record.id,
        CollectionOffer(
          kind: kind, title: record.title,
          sourceID: SourceID.wikidata.value(in: record.sourceID) ?? record.sourceID)
      )
    }
    for (id, offer) in due {
      let found = try? await engine.collect(offer)
      // Read after the wait: the journal may have been re-read meanwhile (the app came
      // forward), and a record from the old context can't take new slots. Gone: skip it.
      // The engine falls back to the closest search hit: another show is never merged in.
      // Incomplete (a source down): kept as it is, tried again next time.
      guard let found, found.isComplete, let record = try? collectionRecord(id: id),
        Self.sameSource(found.sourceID, record.sourceID)
      else { continue }
      record.sourceID = found.sourceID
      Self.merge(found, into: record, context: context)
      record.refreshedAt = now()
      try? commit()
    }
  }

  /// The same source item, whatever prefix it was stored under ("itunes:1" kept by an older
  /// version, "itunes-show:1" now).
  static func sameSource(_ one: String, _ other: String) -> Bool {
    one == other || one.split(separator: ":").last == other.split(separator: ":").last
  }

  /// The fresh slots in their order, each matched to the one kept: every slot by the source's
  /// ID first, then those left by title (and length, for a podcast's recurring titles), so a
  /// new episode never takes the slot of a kept one with the same title. A kept slot the source
  /// dropped goes back after the one it followed.
  private static func merge(
    _ found: FoundCollection, into record: CollectionRecord, context: ModelContext
  ) {
    if let cover = found.coverURL { record.coverURLString = cover.absoluteString }
    let kept = (record.slots ?? []).sorted { $0.order < $1.order }
    let byID = Dictionary(
      kept.map { ($0.sourceSlotID, $0) }, uniquingKeysWith: { first, _ in first })
    var matched = Set<PersistentIdentifier>()
    var matches: [SlotRecord?] = found.slots.map { slot in
      byID[slot.id].flatMap { matched.insert($0.persistentModelID).inserted ? $0 : nil }
    }
    // Left by both: by title, in the kept order.
    var byTitle = Dictionary(
      grouping: kept.filter { !matched.contains($0.persistentModelID) },
      by: { TitleKey.of($0.title) })
    for (index, slot) in found.slots.enumerated() where matches[index] == nil {
      let key = TitleKey.of(slot.title)
      guard
        let at = byTitle[key]?.firstIndex(where: {
          CollectionSlot.lengthsAgree(
            $0.durationMinutes, slot.durationMinutes, mediaType: slot.mediaType)
        }), let match = byTitle[key]?.remove(at: at)
      else { continue }
      matches[index] = match
      matched.insert(match.persistentModelID)
    }
    var ordered: [SlotRecord] = []
    for (slot, match) in zip(found.slots, matches) {
      if let match {
        update(match, from: slot)
        ordered.append(match)
      } else {
        let new = SlotRecord(slot, order: 0)
        context.insert(new)
        new.collection = record
        ordered.append(new)
      }
    }
    // Dropped by the source: after the kept slot it followed (or first).
    var previous: SlotRecord?
    for slot in kept {
      if matched.contains(slot.persistentModelID) {
        previous = slot
        continue
      }
      let at = previous.flatMap { prev in ordered.firstIndex { $0 === prev } }.map { $0 + 1 } ?? 0
      ordered.insert(slot, at: at)
      previous = slot
    }
    for (order, slot) in ordered.enumerated() { slot.order = order }
  }

  /// What the source now says about a kept slot (its number and place exactly, even when it no
  /// longer gives one). Its ID and title stay: entries logged from it
  /// are matched by them.
  private static func update(_ record: SlotRecord, from slot: CollectionSlot) {
    record.coverURLString = slot.coverURL?.absoluteString ?? record.coverURLString
    // Numbers follow the source's rule as it is now (a count may become seasons).
    record.number = slot.number
    record.durationMinutes = slot.durationMinutes ?? record.durationMinutes
    record.urlString = slot.url?.absoluteString ?? record.urlString
    record.place = slot.place
    record.year = slot.year ?? record.year
    let titles = Set(record.otherTitlesRaw.split(separator: "\n").map(String.init))
    let more = slot.titles.filter { $0 != record.title && !titles.contains($0) }
    if !more.isEmpty {
      record.otherTitlesRaw =
        ((record.otherTitlesRaw.isEmpty ? [] : [record.otherTitlesRaw])
        + more).joined(separator: "\n")
    }
  }
}
