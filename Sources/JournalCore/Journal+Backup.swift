import Foundation
import SwiftData

/// What a restore did: items new to this journal, and items that were already there (matched
/// by id) and got overwritten with the backup's version.
public struct RestoreSummary: Equatable, Sendable {
  public let added: Int
  public let updated: Int
}

/// The backup file: everything in the journal, versioned so a later format can read this one.
/// Version 1 was mull 1's: mull 2 starts fresh and refuses them. Version 3 added collections,
/// chosen covers, voices' pictures and pictures of one's own; version 2 still restores.
struct BackupFile: Codable {
  static let currentVersion = 3
  var version: Int
  var items: [BackupItem]
  /// Default fields per media type key (see `TemplateRecord`).
  var templates: [String: [FieldSpec]]
  /// Words per minute; missing in older backups.
  var readingSpeed: Int?
  /// What I think of each voice; missing in older backups.
  var voiceNotes: [BackupVoiceNote]?
  /// Media colours by media type key (all of them); missing in older backups.
  var mediaColours: [String: Int]?
  /// Every collection; missing before version 3.
  var collections: [BackupCollection]?
  /// Pictures of one's own chosen as covers or voices' pictures, by file name; missing before
  /// version 3.
  var ownPictures: [String: Data]?
}

struct BackupVoiceNote: Codable {
  var name: String
  var heading: String?
  var text: String
  /// The picture found, whether it was looked up, and one chosen by hand; missing before
  /// version 3.
  var picture: String?
  var pictureLookedUp: Bool?
  var chosenPicture: String?
}

struct BackupItem: Codable {
  var id: UUID
  var title: String
  var mediaType: String?
  var creator: String?
  var coverURL: String?
  var sourceURL: String?
  var externalID: String?
  var loggedAt: Date
  var rating: Int?
  var durationMinutes: Int?
  var isInProgress: Bool
  var savedForLaterAt: Date?
  var tags: [String]
  var fields: [ReflectionField]
  var sessions: [BackupSession]
  var pageCount: Int?
  var wordCount: Int?
  var lengthTypedByHand: Bool?
  var isFiction: Bool?
  var genre: String?
  /// Missing in older backups (they predate Stopped).
  var isStopped: Bool?
  /// Series; missing in older backups.
  var season: Int?
  var episode: Int?
  /// Missing in older backups.
  var coverPage: String?
  /// A cover chosen by hand; missing before version 3.
  var chosenCover: String?
}

struct BackupSession: Codable {
  var id: UUID
  var label: String
  var date: Date
  var reflection: Reflection
}

extension Journal {
  /// A complete, lossless backup of the journal as JSON.
  public func backupData() throws -> Data {
    let records = try context.fetch(
      FetchDescriptor<ItemRecord>(sortBy: [SortDescriptor(\.loggedAt)]))
    var items: [BackupItem] = []
    for record in records {
      items.append(
        BackupItem(
          id: record.id, title: record.title, mediaType: record.mediaTypeRaw,
          creator: record.creator, coverURL: record.coverURLString,
          sourceURL: record.sourceURLString, externalID: record.externalID,
          loggedAt: record.loggedAt, rating: record.rating,
          durationMinutes: record.durationMinutes, isInProgress: record.isInProgress,
          savedForLaterAt: record.savedForLaterAt, tags: record.tags,
          fields: (record.fields ?? []).sorted { $0.order < $1.order }.map(ReflectionField.init),
          sessions: try sessions(of: record.id).map {
            BackupSession(id: $0.id, label: $0.label, date: $0.date, reflection: $0.reflection)
          },
          pageCount: record.pageCount, wordCount: record.wordCount,
          lengthTypedByHand: record.lengthTypedByHand, isFiction: record.isFiction,
          genre: record.genre, isStopped: record.isStopped, season: record.season,
          episode: record.episode,
          coverPage: record.coverPageURLString, chosenCover: record.chosenCoverURLString))
    }
    var templates: [String: [FieldSpec]] = [:]
    for template in try context.fetch(FetchDescriptor<TemplateRecord>()) {
      templates[template.mediaTypeKey] = try? JSONDecoder().decode(
        [FieldSpec].self, from: template.payload)
    }
    var file = BackupFile(
      version: BackupFile.currentVersion, items: items, templates: templates,
      // The speed in use, the default included: a restore gives the same one back.
      readingSpeed: try settingsRecord()?.readingWordsPerMinute
        ?? ReadingTime.averageWordsPerMinute,
      voiceNotes: try context.fetch(
        FetchDescriptor<VoiceNoteRecord>(sortBy: [SortDescriptor(\.name)])
      )
      .map {
        BackupVoiceNote(
          name: $0.name, heading: $0.heading, text: $0.text, picture: $0.pictureURLString,
          pictureLookedUp: $0.pictureLookedUp, chosenPicture: $0.chosenPictureURLString)
      },
      mediaColours: Dictionary(
        uniqueKeysWithValues: try mediaColours().map { ($0.key.rawValue, $0.value) }),
      collections: try backupCollections(), ownPictures: nil)
    file.ownPictures = ownPictures(chosenIn: file)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(file)
  }

  /// Restores a backup, merging by id: items already here are overwritten, new ones added.
  @discardableResult
  public func restore(from data: Data) throws -> RestoreSummary {
    struct Header: Decodable { var version: Int }
    let version = try JSONDecoder().decode(Header.self, from: data).version
    guard version <= BackupFile.currentVersion else {
      throw JournalError.unsupportedBackupVersion(version)
    }
    guard version >= 2 else { throw JournalError.backupFromMull1 }
    let file = try JSONDecoder().decode(BackupFile.self, from: data)
    var added = 0
    var updated = 0
    for entry in file.items {
      let record: ItemRecord
      if let existing = try? itemRecord(entry.id) {
        record = existing
        updated += 1
      } else {
        record = ItemRecord(title: entry.title, mediaType: nil, loggedAt: entry.loggedAt)
        record.id = entry.id
        context.insert(record)
        added += 1
      }
      record.title = entry.title
      record.mediaTypeRaw = entry.mediaType
      record.creator = entry.creator
      record.coverURLString = entry.coverURL
      record.sourceURLString = entry.sourceURL
      record.externalID = entry.externalID
      record.loggedAt = entry.loggedAt
      record.rating = entry.rating
      record.durationMinutes = entry.durationMinutes
      record.isInProgress = entry.isInProgress
      record.savedForLaterAt = entry.savedForLaterAt
      record.tags = entry.tags
      record.pageCount = entry.pageCount
      record.wordCount = entry.wordCount
      record.lengthTypedByHand = entry.lengthTypedByHand ?? false
      record.isFiction = entry.isFiction
      record.genre = entry.genre
      record.isStopped = entry.isStopped ?? false
      record.season = entry.season
      record.episode = entry.episode
      record.coverPageURLString = entry.coverPage
      record.chosenCoverURLString = entry.chosenCover
      for old in record.fields ?? [] { context.delete(old) }
      record.fields = entry.fields.enumerated().map { FieldRecord($1, order: $0) }
      try replaceSessions(of: entry.id, with: entry.sessions)
    }
    if let colours = file.mediaColours {
      try storeColours(
        Dictionary(
          uniqueKeysWithValues: colours.compactMap { key, hex in
            MediaType(rawValue: key).map { ($0, hex) }
          }))
    }
    try restoreCollections(file.collections ?? [])
    try restoreOwnPictures(file.ownPictures ?? [:])
    for note in file.voiceNotes ?? [] {
      try saveVoiceNote(of: note.name, text: note.text)
      try renameVoiceNoteHeading(of: note.name, to: note.heading ?? "")
      // Older backups say nothing of pictures: what's here stays.
      guard let lookedUp = note.pictureLookedUp else { continue }
      let record = try voiceNoteRecordCreating(note.name)
      record.pictureURLString = note.picture
      record.pictureLookedUp = lookedUp
      record.chosenPictureURLString = note.chosenPicture
    }
    if let speed = file.readingSpeed {
      let settings = try settingsRecordCreating()
      settings.readingWordsPerMinute = speed
    }
    for (key, specs) in file.templates {
      if key == Self.episodeKey {
        try makeEpisodeDefault(
          Reflection(fields: specs.map { ReflectionField(kind: $0.kind, prompt: $0.prompt) }))
        continue
      }
      let type = MediaType(rawValue: key)
      if key == TemplateRecord.unsortedKey || type != nil {
        try makeDefault(
          Reflection(fields: specs.map { ReflectionField(kind: $0.kind, prompt: $0.prompt) }),
          for: type)
      }
    }
    try commit()
    return RestoreSummary(added: added, updated: updated)
  }

  private func replaceSessions(of itemID: UUID, with sessions: [BackupSession]) throws {
    for old in try context.fetch(
      FetchDescriptor<SessionRecord>(predicate: #Predicate { $0.itemID == itemID }))
    {
      context.delete(old)
    }
    for session in sessions {
      let record = SessionRecord(
        itemID: itemID, label: session.label, date: session.date,
        payload: try JSONEncoder().encode(session.reflection))
      record.id = session.id
      context.insert(record)
    }
  }
}

extension Journal {
  /// The files behind every picture of one's own the backup refers to, by name.
  fileprivate func ownPictures(chosenIn file: BackupFile) -> [String: Data] {
    let chosen =
      file.items.compactMap(\.chosenCover)
      + (file.collections ?? []).compactMap(\.chosenCover)
      + (file.voiceNotes ?? []).compactMap(\.chosenPicture)
    var pictures: [String: Data] = [:]
    for string in chosen {
      guard let url = URL(string: string), let name = OwnCover.fileName(of: url),
        let data = try? Data(contentsOf: ownCoversFolder.appending(path: name))
      else { continue }
      pictures[name] = data
    }
    return pictures
  }

  fileprivate func restoreOwnPictures(_ pictures: [String: Data]) throws {
    guard !pictures.isEmpty else { return }
    try FileManager.default.createDirectory(at: ownCoversFolder, withIntermediateDirectories: true)
    for (name, data) in pictures where OwnCover.fileName(of: OwnCover.url(named: name)) == name {
      try data.write(to: ownCoversFolder.appending(path: name), options: .atomic)
    }
  }
}
