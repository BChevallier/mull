import Foundation
import SwiftData

extension Journal {
  /// Makes an empty collection with only a name, filled by hand like a playlist. Returns its ID.
  @discardableResult
  public func newCollection(named name: String) throws -> UUID {
    let title = try Self.collectionName(name)
    let record = CollectionRecord(
      kind: .list, title: title, sourceID: "mull-list:\(UUID().uuidString)", coverURL: nil,
      createdAt: now())
    record.openedAt = now()
    context.insert(record)
    try commit()
    return record.id
  }

  /// Renames a collection. "Want to" keeps its name.
  public func renameCollection(_ id: UUID, to name: String) throws {
    guard let record = try collectionRecord(id: id) else { throw JournalError.itemNotFound }
    guard record.sourceID != Self.wantToSourceID else { throw JournalError.cannotChangeWantTo }
    record.title = try Self.collectionName(name)
    try commit()
  }

  private static func collectionName(_ name: String) throws -> String {
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty else { throw JournalError.emptyTitle }
    return title
  }
}
