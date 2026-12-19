import Foundation
import SwiftData

/// An item parked with "Later", and how visible it still is.
public struct SavedItem: Identifiable, Equatable, Sendable {
  public let item: LoggedItem
  /// 1 when just saved, fading linearly to `savedForLaterMinimumOpacity` after 7 days.
  public let opacity: Double
  public var id: UUID { item.id }
}

extension Journal {
  public static let savedForLaterLifetime: TimeInterval = 7 * 86_400
  public static let savedForLaterMinimumOpacity = 0.3

  /// Parks an item for a reflection later. No reminders, ever: it just fades from the list.
  public func saveForLater(_ itemID: UUID) throws {
    try itemRecord(itemID).savedForLaterAt = now()
    try commit()
  }

  /// Takes an item back out of Saved for later; it stays in the library.
  public func unsaveForLater(_ itemID: UUID) throws {
    try itemRecord(itemID).savedForLaterAt = nil
    try commit()
  }

  /// Saved for later, or taken back out (the wall's "Later").
  public func toggleSavedForLater(_ itemID: UUID) throws {
    if try isSavedForLater(itemID) {
      try unsaveForLater(itemID)
    } else {
      try saveForLater(itemID)
    }
  }

  /// Whether the item still shows in Saved for later (saved in the last 7 days).
  public func isSavedForLater(_ itemID: UUID) throws -> Bool {
    _ = changes
    guard let saved = try itemRecord(itemID).savedForLaterAt else { return false }
    return saved > savedForLaterCutoff
  }

  /// Saved before this, an item has left Saved for later.
  var savedForLaterCutoff: Date { now().addingTimeInterval(-Self.savedForLaterLifetime) }

  /// Items saved for later in the last 7 days, newest first. Older ones have left the list
  /// but stay in the library.
  public func savedForLater() throws -> [SavedItem] {
    _ = changes
    let cutoff = savedForLaterCutoff
    let records = try context.fetch(
      FetchDescriptor<ItemRecord>(
        predicate: #Predicate { ($0.savedForLaterAt ?? cutoff) > cutoff },
        sortBy: [SortDescriptor(\.savedForLaterAt, order: .reverse)]))
    return records.compactMap { record in
      guard let saved = record.savedForLaterAt else { return nil }
      let age = now().timeIntervalSince(saved) / Self.savedForLaterLifetime
      let opacity = 1 - (1 - Self.savedForLaterMinimumOpacity) * min(1, max(0, age))
      return SavedItem(item: LoggedItem(record), opacity: opacity)
    }
  }
}
