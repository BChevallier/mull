import Foundation
import SwiftData

extension Journal {
  /// Items whose title, creator, tags, written answers or own questions contain every word of
  /// the query, ignoring case and accents (ß matches ss), only of `mediaType` when one is
  /// chosen. Newest first.
  public func search(_ query: String, mediaType: MediaType? = nil) throws -> [LoggedItem] {
    // Matches written answers too: told about typing, not only other changes.
    _ = changes
    _ = textChanges
    let words = TextMatch.folded(query).split(whereSeparator: \.isWhitespace).map(String.init)
    guard !words.isEmpty else { return [] }
    let records = try context.fetch(
      FetchDescriptor<ItemRecord>(sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]))
    return records.filter { record in
      if let mediaType, record.mediaTypeRaw != mediaType.rawValue { return false }
      let text = TextMatch.folded(Self.searchableText(of: record))
      return words.allSatisfy { text.contains($0) }
    }.map(LoggedItem.init)
  }

  private static func searchableText(of record: ItemRecord) -> String {
    var parts = [record.title, record.creator ?? ""] + record.tags
    for field in record.fields ?? [] { parts += [field.answer, field.prompt ?? ""] }
    return parts.joined(separator: " ")
  }

}
