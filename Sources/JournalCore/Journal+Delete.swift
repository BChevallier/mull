import Foundation
import SwiftData

extension Journal {
  /// Deletes an entry with its reflection (cascade) and sessions. Unknown IDs are ignored.
  public func deleteItem(_ itemID: UUID) throws {
    for record in try context.fetch(
      FetchDescriptor<ItemRecord>(predicate: #Predicate { $0.id == itemID }))
    {
      context.delete(record)
    }
    for session in try context.fetch(
      FetchDescriptor<SessionRecord>(predicate: #Predicate { $0.itemID == itemID }))
    {
      context.delete(session)
    }
    try commit()
  }
}
