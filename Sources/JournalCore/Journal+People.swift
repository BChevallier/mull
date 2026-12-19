import Foundation
import SwiftData

/// What kind of creator someone is, from the medium most of their items are in.
public enum CreatorKind: String, CaseIterable, Sendable {
  case author, host, channel, site, director, creator

  init(mostly type: MediaType?) {
    switch type {
    case .book, nil: self = .author
    case .podcastEpisode: self = .host
    case .video: self = .channel
    case .article: self = .site
    case .film: self = .director
    case .series: self = .creator
    }
  }
}

/// A creator and how much of them is in the journal (the People view).
public struct Person: Identifiable, Equatable, Sendable {
  public let name: String
  public let kind: CreatorKind
  public let itemCount: Int
  public let totalMinutes: Int
  /// Average of the rated items, `nil` if none is rated.
  public let averageRating: Double?
  /// How many items per medium, for the small colour marks.
  public let mediaCounts: [MediaType: Int]
  /// The medium most of their items are in, for their colour.
  public var mainMedium: MediaType? { mediaCounts.max { $0.value < $1.value }?.key }
  /// Their picture (a chosen one, else the one the sources found); `nil`: their initials.
  public var pictureURL: URL?
  public var id: String { name }

  /// Up to two letters for a voice without a picture: the first word's and the last's.
  public static func initials(of name: String) -> String {
    let words = name.split(whereSeparator: \.isWhitespace)
    guard let first = words.first?.first else { return "" }
    guard words.count > 1, let last = words.last?.first else { return String(first).uppercased() }
    return (String(first) + String(last)).uppercased()
  }

  /// A podcast or a series: its page lists every episode, not only those with writing.
  public var isShow: Bool { kind == .host || kind == .creator }
}

/// One of a person's items with what was written about it.
public struct KeptItem: Identifiable, Equatable, Sendable {
  public let id: UUID
  public let title: String
  public let mediaType: MediaType?
  public let loggedAt: Date
  public let takeaways: [String]
  /// 1–5, `nil` when not rated.
  public let rating: Int?
}

/// One line in a voice's list of entries.
public struct VoiceEntry: Identifiable, Equatable, Sendable {
  public let id: UUID
  public let title: String
  public let mediaType: MediaType?
  public let loggedAt: Date
  /// 1–5, `nil` when not rated.
  public let rating: Int?
}

extension Journal {
  /// Everyone with at least one item, most hours first (then most items).
  public func people(kind: CreatorKind? = nil) throws -> [Person] {
    let all = try items()
    let counted = countedMinutes(all)
    let byCreator = Dictionary(grouping: all.filter { $0.creator != nil }) { $0.creator! }
    let pictures = try voicePictures()
    let people = byCreator.map { name, items -> Person in
      var counts: [MediaType: Int] = [:]
      for item in items { if let type = item.mediaType { counts[type, default: 0] += 1 } }
      let ratings = items.compactMap(\.rating)
      return Person(
        name: name,
        kind: CreatorKind(mostly: counts.max { $0.value < $1.value }?.key),
        itemCount: items.count,
        totalMinutes: items.compactMap { counted[$0.id] }.reduce(0, +),
        averageRating: ratings.isEmpty ? nil : Double(ratings.reduce(0, +)) / Double(ratings.count),
        mediaCounts: counts, pictureURL: pictures[name])
    }
    return
      people
      .filter { kind == nil || $0.kind == kind }
      .sorted {
        ($0.totalMinutes, $0.itemCount, $1.name) > ($1.totalMinutes, $1.itemCount, $0.name)
      }
  }

  private func takeaways(of itemID: UUID) throws -> [String] {
    try savedReflection(for: itemID).fields
      .filter { $0.kind == .takeaway }.map(\.answer)
      .filter { !$0.isBlank }
  }

  /// Every entry from a voice, newest first, with or without takeaways.
  public func voiceEntries(_ name: String) throws -> [VoiceEntry] {
    try items().filter { $0.creator == name }.map {
      VoiceEntry(
        id: $0.id, title: $0.title, mediaType: $0.mediaType, loggedAt: $0.loggedAt,
        rating: $0.rating)
    }
  }

  /// A person's items that have written takeaways, newest first.
  public func kept(from name: String) throws -> [KeptItem] {
    try items().filter { $0.creator == name }.compactMap { item in
      let takeaways = try takeaways(of: item.id)
      guard !takeaways.isEmpty else { return nil }
      return KeptItem(
        id: item.id, title: item.title, mediaType: item.mediaType, loggedAt: item.loggedAt,
        takeaways: takeaways, rating: item.rating)
    }
  }

  /// A typed creator name as it's stored: without spaces or line breaks around it.
  public static func creatorName(typed text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Renames a creator on all their items. Renaming to an existing name merges the two.
  public func renameCreator(_ name: String, to newName: String) throws {
    let target = Self.creatorName(typed: newName)
    guard !target.isEmpty, target != name else { return }
    let records = try context.fetch(
      FetchDescriptor<ItemRecord>(predicate: #Predicate { $0.creator == name }))
    for record in records { record.creator = target }
    try moveVoiceNote(from: name, to: target)
    try commit()
  }
}
