import Foundation
import SwiftData

extension Journal {
  /// Plain Markdown, one note per item and per collection, no Obsidian-only syntax: imports
  /// into Notion, Logseq, Bear or Craft.
  public func exportMarkdown() throws -> [ExportFile] {
    var used = Set<String>()
    var noteNames: [UUID: String] = [:]
    let items = try allRecords().map { record in
      var name = VaultText.noteName(record)
      if used.contains(name) { name += " \(record.id.uuidString.prefix(4))" }
      used.insert(name)
      noteNames[record.id] = name
      var meta = [VaultText.typeName(record.mediaType)]
      if let creator = record.creator { meta.append(creator) }
      if let place = record.episodePlace { meta.append(place.display) }
      meta.append(VaultText.day(record.loggedAt))
      if let rating = record.rating { meta.append(String(repeating: "★", count: rating)) }
      switch record.status {
      case .inProgress: meta.append("In progress")
      case .stopped: meta.append("Stopped")
      case .finished: break
      }
      var parts = ["# \(record.title)", "*\(meta.joined(separator: " · "))*"]
      if !record.tags.isEmpty { parts.append("Tags: \(record.tags.joined(separator: ", "))") }
      parts += VaultText.sections(for: fields(of: record))
      return ExportFile(path: "\(name).md", contents: parts.joined(separator: "\n\n") + "\n")
    }
    return items + (try collectionMarkdownNotes(linking: noteNames))
  }

  private func allRecords() throws -> [ItemRecord] {
    try context.fetch(
      FetchDescriptor<ItemRecord>(sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]))
  }

  private func fields(of record: ItemRecord) -> [ReflectionField] {
    (record.fields ?? []).sorted { $0.order < $1.order }.map(ReflectionField.init)
  }
}
