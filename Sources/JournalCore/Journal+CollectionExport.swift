import Foundation

extension Journal {
  /// One Obsidian note per collection, in `Collections/`: its titles in order (logged ones
  /// linked to their notes, removed ones left out) and its review. `notes` names each entry's
  /// note by the entry's id.
  func collectionVaultNotes(linking notes: [UUID: String]) throws -> [ExportFile] {
    var used = Set<String>()
    return try collections().map { collection in
      let name = Self.uniqueName(VaultText.fileName(collection.title), id: collection.id, in: &used)
      let lines = collection.slots.map { slot in
        slot.entryID.flatMap { notes[$0] }.map { "- [[\($0)]]" } ?? "- \(slot.title)"
      }
      let front = "---\nmull_id: collection-\(collection.id.uuidString)\n---"
      return ExportFile(
        path: "Collections/\(name).md",
        contents: front + "\n\n" + Self.note(collection, lines: lines))
    }
  }

  /// The same in plain Markdown: `<name> (collection).md`, links to the entries' files.
  func collectionMarkdownNotes(linking notes: [UUID: String]) throws -> [ExportFile] {
    var used = Set<String>()
    return try collections().map { collection in
      let base = "\(VaultText.fileName(collection.title)) (collection)"
      let name = Self.uniqueName(base, id: collection.id, in: &used)
      let lines = collection.slots.map { slot in
        guard let note = slot.entryID.flatMap({ notes[$0] }),
          let path = "\(note).md".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
        else { return "- \(slot.title)" }
        return "- [\(slot.title)](\(path))"
      }
      return ExportFile(path: "\(name).md", contents: Self.note(collection, lines: lines))
    }
  }

  /// "# Title", the list, then the review: its stars, takeaways and text.
  private static func note(_ collection: CollectionOverview, lines: [String]) -> String {
    var parts = ["# \(collection.title)"]
    if !lines.isEmpty { parts.append(lines.joined(separator: "\n")) }
    if let review = collection.review {
      var block = [
        "## Review" + (review.rating.map { "\n" + String(repeating: "★", count: $0) } ?? "")
      ]
      let takeaways = review.takeaways.filter { !$0.isBlank }
      if !takeaways.isEmpty { block.append(takeaways.map { "- \($0)" }.joined(separator: "\n")) }
      if !review.text.isBlank { block.append(review.text) }
      parts.append(block.joined(separator: "\n\n"))
    }
    return parts.joined(separator: "\n\n") + "\n"
  }

  private static func uniqueName(_ name: String, id: UUID, in used: inout Set<String>) -> String {
    let unique = used.contains(name) ? "\(name) \(id.uuidString.prefix(4))" : name
    used.insert(unique)
    return unique
  }
}
