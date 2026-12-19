import Foundation
import SwiftData

extension Journal {
  /// A random entry to reread (the dice, like Obsidian's "Open random note"). Only entries
  /// with something written count, since an empty one has nothing to reread; when none has,
  /// any entry will do. Never `excluding` (the one already open). `nil` when there's nothing.
  public func randomEntry(
    excluding open: UUID?, using random: inout some RandomNumberGenerator
  ) throws -> LoggedItem? {
    let records = try context.fetch(FetchDescriptor<ItemRecord>()).filter { $0.id != open }
    let written = records.filter { record in
      (record.fields ?? []).contains {
        !$0.answer.isBlank
      }
    }
    let pool = written.isEmpty ? records : written
    return pool.randomElement(using: &random).map(LoggedItem.init)
  }

  public func randomEntry(excluding open: UUID?) throws -> LoggedItem? {
    var random = SystemRandomNumberGenerator()
    return try randomEntry(excluding: open, using: &random)
  }
}
