import Foundation
import SwiftData

/// One file of an exported Obsidian vault, as data. A thin layer in the app writes these to the
/// folder the user picks, so the export itself is tested without touching the disk.
public struct ExportFile: Equatable, Sendable {
  public let path: String
  public let contents: String

  public init(path: String, contents: String) {
    self.path = path
    self.contents = contents
  }
}

/// What re-exporting into an existing vault does: notes are matched by `mull_id`, so a renamed
/// item moves its note instead of duplicating it. Notes mull didn't create are never touched:
/// when one sits where mull's note goes, mull's is written next to it as "<name> (mull).md".
public enum VaultPlan {
  public enum Operation: Equatable, Sendable {
    case move(from: String, to: String)
    case write(path: String, contents: String)
  }

  /// `existing` maps vault-relative paths of the `.md` files already in the folder to their text.
  public static func make(export: [ExportFile], existing: [String: String]) -> [Operation] {
    var pathsByID: [String: String] = [:]
    for (path, text) in existing {
      if let id = noteID(in: text) { pathsByID[id] = path }
    }
    var taken = Set(export.map(\.path))
    var operations: [Operation] = []
    for file in export {
      let id = noteID(in: file.contents)
      let path = freePath(for: file.path, id: id, existing: existing, taken: &taken)
      if existing[path] == file.contents { continue }
      if let id, let old = pathsByID[id], old != path, existing[path] == nil {
        operations.append(.move(from: old, to: path))
        if existing[old] == file.contents { continue }
      }
      operations.append(.write(path: path, contents: file.contents))
    }
    return operations
  }

  /// `path` when it's free or holds this note already; otherwise the first of "<name> (mull)",
  /// "<name> (mull 2)", … that is.
  private static func freePath(
    for path: String, id: String?, existing: [String: String], taken: inout Set<String>
  ) -> String {
    func isOurs(_ candidate: String) -> Bool {
      guard let text = existing[candidate] else { return true }
      return id != nil && noteID(in: text) == id
    }
    if isOurs(path) { return path }
    let base = path.hasSuffix(".md") ? String(path.dropLast(3)) : path
    var number = 1
    while true {
      let candidate = "\(base) (mull\(number == 1 ? "" : " \(number)")).md"
      if isOurs(candidate), taken.insert(candidate).inserted || existing[candidate] != nil {
        return candidate
      }
      number += 1
    }
  }

  /// The note's id: the rest of its `mull_id:` line (`afterthought_id:` in notes written before
  /// the app was renamed). Creators' ids contain spaces.
  static func noteID(in text: String) -> String? {
    text.firstMatch(of: /(?m)^(?:mull|afterthought)_id: *(.+?) *$/).map { String($0.output.1) }
  }
}

extension Journal {
  /// The whole journal as an Obsidian vault: `Items/` (one note per item, with frontmatter),
  /// `People/` (creators as linked notes), `Collections/` (their titles in order, linked) and
  /// `Templates/` (the default fields per media type).
  public func exportVault() throws -> [ExportFile] {
    let records = try context.fetch(
      FetchDescriptor<ItemRecord>(sortBy: [SortDescriptor(\.loggedAt, order: .reverse)]))
    var files: [ExportFile] = []
    var usedPaths = Set<String>()
    var itemsByCreator: [String: [String]] = [:]
    var noteNames: [UUID: String] = [:]

    for record in records {
      var name = VaultText.noteName(record)
      if usedPaths.contains(name) { name += " \(record.id.uuidString.prefix(4))" }
      usedPaths.insert(name)
      noteNames[record.id] = name
      files.append(
        ExportFile(path: "Items/\(name).md", contents: try itemNote(record)))
      if let creator = record.creator, !creator.isEmpty {
        itemsByCreator[creator, default: []].append(name)
      }
    }
    for (creator, notes) in itemsByCreator.sorted(by: { $0.key < $1.key }) {
      var links = notes.map { "- [[\($0)]]" }.joined(separator: "\n")
      let voiceNote = try voiceNote(of: creator)
      if !voiceNote.text.isBlank {
        links += "\n\n## \(voiceNote.heading)\n\(voiceNote.text)"
      }
      files.append(
        ExportFile(
          path: "People/\(VaultText.fileName(creator)).md",
          contents:
            "---\nmull_id: person-\(VaultText.fileName(creator))\n---\n\n# \(creator)\n\n\(links)\n"
        ))
    }
    files += try collectionVaultNotes(linking: noteNames)
    for type in MediaType.allCases {
      files.append(
        ExportFile(
          path: "Templates/\(VaultText.typeName(type)).md",
          // A series entry is an episode: it asks what episodes ask.
          contents: VaultText.template(
            type: type,
            fields: type == .series ? try episodeFields() : try templateFields(for: type))))
    }
    files.append(
      ExportFile(
        path: "Templates/Session.md",
        contents: "---\nmull_id: template-session\n---\n\n### {{title}}\n- \n"))
    return files
  }

  private func itemNote(_ record: ItemRecord) throws -> String {
    var front = ["---", "type: \(VaultText.typeKey(record.mediaType))"]
    if let creator = record.creator {
      front.append("creator: \(VaultText.quote("[[\(creator)]]"))")
    }
    if let url = record.sourceURLString { front.append("url: \(VaultText.quote(url))") }
    front.append("logged: \(VaultText.day(record.loggedAt))")
    if let rating = record.rating { front.append("rating: \(rating)") }
    if !record.tags.isEmpty {
      let tags = record.tags.map(VaultText.quote).joined(separator: ", ")
      front.append("tags: [\(tags)]")
    }
    if let minutes = record.durationMinutes { front.append("duration_minutes: \(minutes)") }
    if let place = record.episodePlace, let show = record.creator {
      front.append("show: \(VaultText.quote(show))")
      front.append("season: \(place.season)")
      front.append("episode: \(place.episode)")
    }
    switch record.status {
    case .inProgress: front.append("status: in progress")
    case .stopped: front.append("status: stopped")
    case .finished: break
    }
    front.append("mull_id: \(record.id.uuidString)")
    front.append("---")

    let fields = (record.fields ?? []).sorted { $0.order < $1.order }
    var body = ["# \(record.title)"]
    body += VaultText.sections(for: fields.map(ReflectionField.init))
    let sessions = try sessions(of: record.id)
    if !sessions.isEmpty {
      var lines = ["## Sessions"]
      for session in sessions {
        lines.append("### \(session.label) · \(VaultText.day(session.date))")
        lines += session.reflection.fields.map(\.answer).filter { !$0.isBlank }.map { "- \($0)" }
      }
      body.append(lines.joined(separator: "\n"))
    }
    return front.joined(separator: "\n") + "\n\n" + body.joined(separator: "\n\n") + "\n"
  }
}

/// Text helpers for the vault. Headings are English for now (the export isn't localised yet).
enum VaultText {
  static let connectionHeading = "How does this connect to something you already know?"

  static func defaultHeading(_ kind: FieldKind) -> String {
    switch kind {
    case .connection: connectionHeading
    case .review: "Review"
    case .takeaway: "Takeaways"
    case .custom: "Notes"
    }
  }

  static func sections(for fields: [ReflectionField]) -> [String] {
    var sections: [String] = []
    let takeaways = fields.filter { $0.kind == .takeaway && !$0.answer.isBlank }
    if !takeaways.isEmpty {
      sections.append(
        "## \(takeaways.first?.prompt ?? "Takeaways")\n"
          + takeaways.map { "- \($0.answer)" }.joined(separator: "\n"))
    }
    for field in fields where field.kind != .takeaway && !field.answer.isBlank {
      let heading = field.prompt ?? defaultHeading(field.kind)
      sections.append("## \(heading.isBlank ? "Notes" : heading)\n\(field.answer)")
    }
    return sections
  }

  static func template(type: MediaType, fields: [ReflectionField]) -> String {
    var lines = [
      "---", "type: \(typeKey(type))", "creator: ", "rating: ", "tags: []",
      "mull_id: template-\(typeKey(type))", "---", "", "# {{title}}",
    ]
    if fields.contains(where: { $0.kind == .takeaway }) {
      lines += ["", "## Takeaways"] + fields.filter { $0.kind == .takeaway }.map { _ in "- " }
    }
    for field in fields where field.kind != .takeaway {
      lines += ["", "## \(field.prompt ?? defaultHeading(field.kind))", ""]
    }
    return lines.joined(separator: "\n") + "\n"
  }

  /// The medium as exports write it, in frontmatter and note names: "podcast", "unsorted".
  /// Already in people's notes, so it never changes.
  static func typeKey(_ type: MediaType?) -> String {
    switch type {
    case .book: "book"
    case .podcastEpisode: "podcast"
    case .video: "video"
    case .article: "article"
    case .film: "film"
    case .series: "series"
    case nil: "unsorted"
    }
  }

  /// The medium as a heading or file name: "Podcast", "Unsorted".
  static func typeName(_ type: MediaType?) -> String {
    typeKey(type).capitalized
  }

  /// Safe on macOS, iOS, Windows and in Obsidian links: no / \ : * ? " < > | # ^ [ ].
  /// "Breaking Bad S02E06 Mandala" for an episode (zero-padded, so a folder sorts in order);
  /// "<title> (<type>)" for everything else, e.g. "Breaking Bad (series)".
  static func noteName(_ record: ItemRecord) -> String {
    if let place = record.episodePlace, let show = record.creator {
      let code = String(format: "S%02dE%02d", place.season, place.episode)
      return fileName("\(show) \(code) \(record.title)")
    }
    return "\(fileName(record.title)) (\(typeKey(record.mediaType)))"
  }

  static func fileName(_ text: String) -> String {
    let banned = Set("/\\:*?\"<>|#^[]")
    let kept = String(text.filter { !banned.contains($0) })
    let cleaned = kept.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return cleaned.isEmpty ? "Untitled" : String(cleaned.prefix(120))
  }

  static func quote(_ text: String) -> String {
    "\""
      + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(
        of: "\"", with: "\\\"") + "\""
  }

  static func day(_ date: Date) -> String {
    date.formatted(.iso8601.year().month().day())
  }
}

extension ItemRecord {
  var mediaType: MediaType? { mediaTypeRaw.flatMap(MediaType.init(rawValue:)) }
}
