import Foundation
import SwiftData

/// The field layout a new item of a media type starts with: kinds and prompts, never answers.
struct FieldSpec: Codable, Equatable {
  var kind: FieldKind
  var prompt: String?
}

/// One stored default layout per media type ("Make default for Books").
@Model
final class TemplateRecord {
  /// The media type's raw value, or `unsorted` for items without a type.
  var mediaTypeKey: String = TemplateRecord.unsortedKey
  /// A JSON-encoded `[FieldSpec]`.
  var payload: Data = Data()

  static let unsortedKey = "unsorted"

  init(mediaTypeKey: String, payload: Data) {
    self.mediaTypeKey = mediaTypeKey
    self.payload = payload
  }
}

extension Journal {
  /// The built-in layout: two takeaways, the connection, a review. Headers come from the
  /// field kinds (no prompts).
  static let builtInLayout = layout(takeaways: 2, review: true)
  /// Short things (videos, articles): two takeaways and the connection.
  static let shortLayout = layout(takeaways: 2, review: false)

  static func layout(takeaways: Int, review: Bool) -> [FieldSpec] {
    Array(repeating: FieldSpec(kind: .takeaway), count: takeaways)
      + [FieldSpec(kind: .connection)] + (review ? [FieldSpec(kind: .review)] : [])
  }

  static func builtInLayout(for type: MediaType?) -> [FieldSpec] {
    switch type {
    case .video, .article: shortLayout
    case .book, .film, .series, .podcastEpisode, nil: builtInLayout
    }
  }

  /// Fresh, empty fields for a new item of this type.
  func templateFields(for type: MediaType?) throws -> [ReflectionField] {
    try layout(for: type).map { ReflectionField(kind: $0.kind, prompt: $0.prompt) }
  }

  /// Makes this reflection's field layout (not its answers) the default for future items of
  /// the type. Existing items keep their fields.
  public func makeDefault(_ reflection: Reflection, for type: MediaType?) throws {
    let specs = reflection.fields.map { FieldSpec(kind: $0.kind, prompt: $0.prompt) }
    let payload = try JSONEncoder().encode(specs)
    if let record = try templateRecord(for: type) {
      record.payload = payload
    } else {
      context.insert(TemplateRecord(mediaTypeKey: Self.key(for: type), payload: payload))
    }
    try commit()
  }

  /// Whether the reflection's fields match the type's default layout (answers are ignored), so
  /// the pane only offers "Make default" when there is something to make default.
  public func isDefaultLayout(_ reflection: Reflection, for type: MediaType?) throws -> Bool {
    _ = changes
    return reflection.fields.map { FieldSpec(kind: $0.kind, prompt: $0.prompt) }
      == (try layout(for: type))
  }

  /// The pane's "Make default": an episode updates the episode template, anything else its
  /// type's.
  public func makeDefault(_ reflection: Reflection, for item: LoggedItem) throws {
    if item.episode != nil {
      try makeEpisodeDefault(reflection)
    } else {
      try makeDefault(reflection, for: item.mediaType)
    }
  }

  public func isDefaultLayout(_ reflection: Reflection, for item: LoggedItem) throws -> Bool {
    let defaults: [ReflectionField]
    if item.episode != nil {
      defaults = try episodeFields()
    } else {
      return try isDefaultLayout(reflection, for: item.mediaType)
    }
    _ = changes
    return reflection.fields.map { FieldSpec(kind: $0.kind, prompt: $0.prompt) }
      == defaults.map { FieldSpec(kind: $0.kind, prompt: $0.prompt) }
  }

  private func layout(for type: MediaType?) throws -> [FieldSpec] {
    guard let record = try templateRecord(for: type),
      let specs = try? JSONDecoder().decode([FieldSpec].self, from: record.payload)
    else { return Self.builtInLayout(for: type) }
    return specs
  }

  private func templateRecord(for type: MediaType?) throws -> TemplateRecord? {
    try record(forKey: Self.key(for: type))
  }

  private static func key(for type: MediaType?) -> String {
    type?.rawValue ?? TemplateRecord.unsortedKey
  }
}

// MARK: Defining templates (the Templates view)

extension Journal {
  static let episodeKey = "seriesEpisode"
  /// Series episodes: lighter than a book or a film (and the rating every entry has).
  static let builtInEpisodeLayout = layout(takeaways: 2, review: true)
  /// Sessions start with a single plain field.
  static let builtInSessionLayout = [FieldSpec(kind: .takeaway)]

  /// A media type's default fields, as an empty reflection (the built-in layout until the type
  /// has its own).
  public func template(for type: MediaType?) throws -> Reflection {
    _ = changes
    return Reflection(fields: try templateFields(for: type))
  }

  public func hasOwnTemplate(for type: MediaType?) throws -> Bool {
    _ = changes
    return try templateRecord(for: type) != nil
  }

  /// Back to the built-in layout for future items of this type.
  public func resetTemplate(for type: MediaType?) throws {
    if let record = try templateRecord(for: type) { context.delete(record) }
    try commit()
  }

  /// What a new series episode asks ("Series" in Templates).
  public func episodeTemplate() throws -> Reflection {
    _ = changes
    return Reflection(fields: try episodeFields())
  }

  public func hasOwnEpisodeTemplate() throws -> Bool {
    _ = changes
    return try record(forKey: Self.episodeKey) != nil
  }

  public func makeEpisodeDefault(_ reflection: Reflection) throws {
    try saveLayout(reflection, forKey: Self.episodeKey)
  }

  public func resetEpisodeTemplate() throws {
    try deleteLayout(forKey: Self.episodeKey)
  }

  func episodeFields() throws -> [ReflectionField] {
    try fields(forKey: Self.episodeKey, builtIn: Self.builtInEpisodeLayout)
  }

  func replaceEpisodeFields(of record: ItemRecord) throws {
    record.fields = try episodeFields().enumerated().map { FieldRecord($1, order: $0) }
  }

  private func fields(forKey key: String, builtIn: [FieldSpec]) throws -> [ReflectionField] {
    let specs =
      try record(forKey: key).flatMap {
        try? JSONDecoder().decode([FieldSpec].self, from: $0.payload)
      } ?? builtIn
    return specs.map { ReflectionField(kind: $0.kind, prompt: $0.prompt) }
  }

  private func saveLayout(_ reflection: Reflection, forKey key: String) throws {
    let payload = try JSONEncoder().encode(
      reflection.fields.map { FieldSpec(kind: $0.kind, prompt: $0.prompt) })
    if let record = try record(forKey: key) {
      record.payload = payload
    } else {
      context.insert(TemplateRecord(mediaTypeKey: key, payload: payload))
    }
    try commit()
  }

  private func deleteLayout(forKey key: String) throws {
    if let record = try record(forKey: key) { context.delete(record) }
    try commit()
  }

  private func record(forKey key: String) throws -> TemplateRecord? {
    var descriptor = FetchDescriptor<TemplateRecord>(
      predicate: #Predicate { $0.mediaTypeKey == key })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }

  /// Fresh fields for a new session: always one plain field. A session is anything from
  /// "ch. 3–4" to "the first hour", so no template fits it (one saved earlier is ignored).
  func sessionFields() throws -> [ReflectionField] {
    Self.builtInSessionLayout.map { ReflectionField(kind: $0.kind, prompt: $0.prompt) }
  }
}
