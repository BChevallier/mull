import CryptoKit
import Foundation

/// What a field asks. Prompt text for the built-in kinds is localised by the app, so a stored
/// field stays translatable; only `custom` fields carry their own prompt text.
public enum FieldKind: String, Codable, Sendable, CaseIterable {
  case takeaway
  case connection
  /// The overall verdict, last.
  case review
  case custom
}

public struct ReflectionField: Identifiable, Equatable, Codable, Sendable {
  public let id: UUID
  public var kind: FieldKind
  /// Only for `custom` fields.
  public var prompt: String?
  public var answer: String

  public init(id: UUID = UUID(), kind: FieldKind, prompt: String? = nil, answer: String = "") {
    self.id = id
    self.kind = kind
    self.prompt = prompt
    self.answer = answer
  }
}

/// The editable content of the reflection pane: an optional 1–5 rating and ordered fields.
public struct Reflection: Equatable, Codable, Sendable {
  public var rating: Int?
  public var fields: [ReflectionField]
  public var tags: [String]

  /// Adds a field where its kind belongs: takeaways, then the connection, then the review,
  /// then own questions. It goes after the last field of its kind or of any kind before it.
  public mutating func addField(_ kind: FieldKind, prompt: String? = nil) {
    insert(ReflectionField(kind: kind, prompt: prompt))
  }

  /// Puts a field where its kind belongs (see `addField`).
  mutating func insert(_ field: ReflectionField) {
    let order: [FieldKind] = [.takeaway, .connection, .review, .custom]
    let rank = { (kind: FieldKind) in order.firstIndex(of: kind) ?? order.count }
    let position = fields.lastIndex { rank($0.kind) <= rank(field.kind) }.map { $0 + 1 } ?? 0
    fields.insert(field, at: position)
  }

  public init(rating: Int? = nil, fields: [ReflectionField], tags: [String] = []) {
    self.rating = rating
    self.fields = fields
    self.tags = tags
  }

  // A reflection without a "tags" key (none were added) decodes with no tags.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    rating = try container.decodeIfPresent(Int.self, forKey: .rating)
    fields = try container.decode([ReflectionField].self, forKey: .fields)
    tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
  }

  public static let ratingRange = 1...5

}

extension Reflection {
  /// What an open pane shows after the journal changed (the Safari extension saved, another
  /// window edited): the journal's copy when it differs from what the pane last saved and the
  /// pane has nothing unsaved; `nil` keeps what's shown. Taking it in means the pane's next
  /// edit builds on it instead of writing a stale copy back.
  public static func reloaded(shown: Reflection, lastSaved: Reflection?, stored: Reflection)
    -> Reflection?
  {
    guard let lastSaved, shown == lastSaved, stored != lastSaved else { return nil }
    return stored
  }

  /// This reflection moved onto another type's template (the type changed before saving): the
  /// template's fields (with their prompts), each taking the id and text of the field of the
  /// same kind at the same place among its kind (an own question only when the prompt
  /// matches). Fields with content the template has no place for are kept where their kind
  /// belongs, so nothing written is lost; empty ones go. Rating and tags stay.
  func moved(onto template: Reflection) -> Reflection {
    var left = fields
    var moved = Reflection(rating: rating, fields: [], tags: tags)
    for slot in template.fields {
      let match = left.firstIndex {
        $0.kind == slot.kind && (slot.kind != .custom || $0.prompt == slot.prompt)
      }
      guard let match else {
        moved.fields.append(slot)
        continue
      }
      let typed = left.remove(at: match)
      moved.fields.append(
        ReflectionField(id: typed.id, kind: slot.kind, prompt: slot.prompt, answer: typed.answer))
    }
    for field in left where field.hasContent { moved.insert(field) }
    return moved
  }

  /// Identifies this exact reflection (rating, tags, every field) across processes, so the
  /// Safari popover can tell whether the entry changed since its draft began.
  var fingerprint: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let data = (try? encoder.encode(self)) ?? Data()
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
