import Foundation
import SwiftData

/// Voices' pictures: looked up once from the sources and kept, or chosen by hand.
extension Journal {
  /// Voices whose sources haven't been asked for a picture yet, most hours first.
  public func voicesWithoutPicture() throws -> [Person] {
    let asked = Set(
      try context.fetch(FetchDescriptor<VoiceNoteRecord>()).filter(\.pictureLookedUp).map(\.name))
    return try people().filter { !asked.contains($0.name) }
  }

  /// Keeps what the sources found for a voice (`nil`: nothing); it isn't asked again.
  public func keepFoundPicture(_ url: URL?, ofVoice name: String) throws {
    let record = try voiceNoteRecordCreating(name)
    record.pictureURLString = url?.absoluteString
    record.pictureLookedUp = true
    try commit()
  }

  /// Asks the sources for each voice without a picture yet (the most-heard first) and keeps
  /// what they find, or that they found nothing. A source that can't be reached keeps nothing:
  /// the voice is asked again next time.
  public func findVoicePictures(using engine: CollectionEngine) async {
    for person in (try? voicesWithoutPicture()) ?? [] {
      guard !Task.isCancelled else { return }
      // Not `try?`: it would turn "couldn't ask" into "found nothing".
      let found: URL?
      do {
        found = try await engine.lookUpPicture(forVoice: person.name, kind: person.kind)
      } catch {
        continue
      }
      guard !Task.isCancelled else { return }
      try? keepFoundPicture(found, ofVoice: person.name)
    }
  }

  /// Shows `url` as the voice's picture; `nil` goes back to the one found.
  public func setPicture(_ url: URL?, ofVoice name: String) throws {
    try voiceNoteRecordCreating(name).chosenPictureURLString = url?.absoluteString
    try commit()
  }

  /// A picture was chosen for the voice by hand (it can go back to the one found).
  public func hasChosenPicture(voice name: String) throws -> Bool {
    try voiceNoteRecord(of: name)?.chosenPictureURLString != nil
  }

  /// The pictures a voice's can be changed to: their entries' covers, once each.
  public func pictureChoices(ofVoice name: String) throws -> [URL] {
    Self.distinctCovers(try items().filter { $0.creator == name }.map(\.coverURL))
  }

  /// Each voice's picture by name: the chosen one, else the found one.
  func voicePictures() throws -> [String: URL] {
    var pictures: [String: URL] = [:]
    for record in try context.fetch(FetchDescriptor<VoiceNoteRecord>()) {
      let url = (record.chosenPictureURLString ?? record.pictureURLString)
        .flatMap(URL.init(string:))
      if let url { pictures[record.name] = url }
    }
    return pictures
  }
}
