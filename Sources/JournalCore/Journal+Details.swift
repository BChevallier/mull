import Foundation

extension Journal {
  /// Changes an item's title, creator and media type (double-click editing in the pane).
  /// A blank creator clears it; the reflection fields are left alone.
  public func updateDetails(
    of itemID: UUID, title: String, creator: String?, mediaType: MediaType?
  ) throws {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { throw JournalError.emptyTitle }
    let record = try itemRecord(itemID)
    record.title = trimmed
    let cleanCreator = creator?.trimmingCharacters(in: .whitespacesAndNewlines)
    record.creator = (cleanCreator?.isEmpty ?? true) ? nil : cleanCreator
    record.mediaTypeRaw = mediaType?.rawValue
    try commit()
  }
}

extension Reflection {
  /// Renames a built-in prompt ("Takeaways", the connection question) for this item. The fields
  /// keep their kind and answers; a blank name goes back to the built-in wording.
  public mutating func renamePrompt(of kind: FieldKind, to name: String) {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    for index in fields.indices where fields[index].kind == kind {
      fields[index].prompt = trimmed.isEmpty ? nil : trimmed
    }
  }
}
