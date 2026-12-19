import Foundation
import SwiftData

/// A reading (or listening) session on an item still in progress.
public struct Session: Identifiable, Equatable, Sendable {
  public let id: UUID
  public let label: String
  public let date: Date
  public let reflection: Reflection

  public init(id: UUID, label: String, date: Date, reflection: Reflection) {
    self.id = id
    self.label = label
    self.date = date
    self.reflection = reflection
  }
}

/// A stored session. Its fields are kept as JSON: sessions are small and always edited whole.
@Model
final class SessionRecord {
  var id: UUID = UUID()
  var itemID: UUID = UUID()
  var label: String = ""
  var date: Date = Date.distantPast
  /// A JSON-encoded `Reflection`.
  var payload: Data = Data()

  init(itemID: UUID, label: String, date: Date, payload: Data) {
    self.itemID = itemID
    self.label = label
    self.date = date
    self.payload = payload
  }
}

extension Journal {
  /// Finished, in progress or stopped. Finishing or stopping an item in progress moves it to
  /// today in the gallery, since that's when it ended.
  public func setStatus(_ itemID: UUID, _ status: ItemStatus) throws {
    let item = try itemRecord(itemID)
    if item.isInProgress && status != .inProgress { item.loggedAt = now() }
    item.isInProgress = status == .inProgress
    item.isStopped = status == .stopped
    try commit()
  }

  /// Logs a session ("ch. 3–4") with its single takeaway, filled in or left to fill, in one
  /// save: it never exists without what was written with it.
  @discardableResult
  public func logSession(on itemID: UUID, label: String, takeaway: String = "") throws
    -> Session
  {
    _ = try itemRecord(itemID)
    let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
    var reflection = Reflection(fields: try sessionFields())
    if !reflection.fields.isEmpty { reflection.fields[0].answer = takeaway }
    let record = SessionRecord(
      itemID: itemID, label: label, date: now(),
      payload: try JSONEncoder().encode(reflection))
    context.insert(record)
    try commit()
    return try Session(record)
  }

  public func saveSession(_ sessionID: UUID, label: String, reflection: Reflection) throws {
    var descriptor = FetchDescriptor<SessionRecord>(predicate: #Predicate { $0.id == sessionID })
    descriptor.fetchLimit = 1
    guard let record = try context.fetch(descriptor).first else {
      throw JournalError.itemNotFound
    }
    record.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
    record.payload = try JSONEncoder().encode(reflection)
    try commit()
  }

  /// An item's sessions, oldest first.
  public func sessions(of itemID: UUID) throws -> [Session] {
    _ = changes
    return try context.fetch(
      FetchDescriptor<SessionRecord>(
        predicate: #Predicate { $0.itemID == itemID }, sortBy: [SortDescriptor(\.date)])
    ).map(Session.init)
  }
}

extension Session {
  init(_ record: SessionRecord) throws {
    self.init(
      id: record.id, label: record.label, date: record.date,
      reflection: try JSONDecoder().decode(Reflection.self, from: record.payload))
  }
}

extension Journal {
  /// Removes one session; the others keep their order.
  public func removeSession(_ sessionID: UUID) throws {
    let matches = try context.fetch(
      FetchDescriptor<SessionRecord>(predicate: #Predicate { $0.id == sessionID }))
    for record in matches { context.delete(record) }
    try commit()
  }
}
