import Foundation
import SwiftData

/// What's kept about a voice: what I think of them in general (a director, a host), with a
/// heading I can rename, and their picture.
@Model
final class VoiceNoteRecord {
  /// The voice's name, as on its items (their creator).
  var name: String = ""
  /// `nil` means the default heading, "Notes".
  var heading: String?
  var text: String = ""
  /// The picture the sources found (a photo, artwork, a poster); `nil` when none was.
  var pictureURLString: String?
  /// The sources were asked once: never again, found or not.
  var pictureLookedUp: Bool = false
  /// A picture chosen by hand in place of the found one.
  var chosenPictureURLString: String?

  init(name: String) { self.name = name }
}

/// A voice's notes as the voice page shows them.
public struct VoiceNote: Equatable, Sendable {
  public static let defaultHeading = "Notes"
  public let heading: String
  public let text: String

  public init(heading: String = VoiceNote.defaultHeading, text: String = "") {
    self.heading = heading
    self.text = text
  }
}

extension Journal {
  public func voiceNote(of name: String) throws -> VoiceNote {
    _ = changes
    let record = try voiceNoteRecord(of: name)
    return VoiceNote(
      heading: record?.heading ?? VoiceNote.defaultHeading, text: record?.text ?? "")
  }

  /// Saved as typed, like everything else.
  /// Nothing is written when the text is unchanged (opening a page saves nothing).
  public func saveVoiceNote(of name: String, text: String) throws {
    let record = try voiceNoteRecord(of: name)
    guard text != (record?.text ?? "") else { return }
    try (record ?? voiceNoteRecordCreating(name)).text = text
    try commit()
  }

  /// An empty heading (or "Notes") goes back to the default.
  public func renameVoiceNoteHeading(of name: String, to heading: String) throws {
    let trimmed = heading.trimmingCharacters(in: .whitespacesAndNewlines)
    try voiceNoteRecordCreating(name).heading =
      trimmed.isEmpty || trimmed == VoiceNote.defaultHeading ? nil : trimmed
    try commit()
  }

  /// A renamed voice keeps its notes; merged into another voice, its text is appended there.
  func moveVoiceNote(from name: String, to target: String) throws {
    guard let source = try voiceNoteRecord(of: name) else { return }
    if let existing = try voiceNoteRecord(of: target) {
      // Two own headings: the merged-in one stays, as a line above its text.
      let merged =
        existing.heading != nil && source.heading != nil && !source.text.isEmpty
        ? "\(source.heading!)\n\(source.text)" : source.text
      existing.text = [existing.text, merged].filter { !$0.isEmpty }.joined(separator: "\n\n")
      if existing.heading == nil { existing.heading = source.heading }
      // The name kept keeps its own picture; it takes the merged one's only if it has none.
      if !existing.pictureLookedUp {
        existing.pictureURLString = source.pictureURLString
        existing.pictureLookedUp = source.pictureLookedUp
      }
      if existing.chosenPictureURLString == nil {
        existing.chosenPictureURLString = source.chosenPictureURLString
      }
      context.delete(source)
    } else {
      source.name = target
    }
  }

  func voiceNoteRecord(of name: String) throws -> VoiceNoteRecord? {
    var descriptor = FetchDescriptor<VoiceNoteRecord>(predicate: #Predicate { $0.name == name })
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }

  /// The voice's record, inserted the first time a note or picture is set.
  func voiceNoteRecordCreating(_ name: String) throws -> VoiceNoteRecord {
    if let record = try voiceNoteRecord(of: name) { return record }
    let record = VoiceNoteRecord(name: name)
    context.insert(record)
    return record
  }
}
