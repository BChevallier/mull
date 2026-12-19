import Foundation
import SwiftData

/// Reading time for books and articles: words ÷ the reader's speed.
public enum ReadingTime {
  /// Adult silent reading average (Brysbaert 2019, non-fiction).
  public static let averageWordsPerMinute = 238
  /// A typical trade paperback page.
  public static let wordsPerPage = 300
  /// The longest length kept, in minutes (about 70 days): anything longer is a typo or bad data,
  /// and capping it keeps totals from overflowing.
  public static let maximumMinutes = 100_000
  /// The most pages a book can have.
  public static let maximumPages = 100_000
  /// The most words an article can have.
  public static let maximumWords = 10_000_000

  /// Minutes to read `pages` (preferred) or `words` at `wordsPerMinute`; at least 1.
  public static func minutes(pages: Int?, words: Int?, wordsPerMinute: Int) -> Int? {
    let total: Int
    if let pages, pages > 0 {
      total = min(pages, maximumPages) * wordsPerPage
    } else if let words, words > 0 {
      total = min(words, maximumWords)
    } else {
      return nil
    }
    return max(1, Int((Double(total) / Double(max(wordsPerMinute, 1))).rounded()))
  }

  /// A length typed in the pane: "90", "90 min", "1h 30", "1:30", "2.5h". `nil` if unreadable
  /// or longer than `maximumMinutes`.
  public static func minutes(typed text: String) -> Int? {
    let clean = text.lowercased().trimmingCharacters(in: .whitespaces)
    // ASCII digits only: `\d` alone matches any script's digits, which `Int` can't parse.
    if let match = clean.wholeMatch(of: /(\d+):(\d{1,2})/.asciiOnlyDigits()) {
      guard let hours = Int(match.1), hours <= maximumMinutes / 60, let minutes = Int(match.2)
      else { return nil }
      return inRange(hours * 60 + minutes)
    }
    if let match = clean.wholeMatch(
      of: /(\d+(?:\.\d+)?)\s*h(?:ours?)?\s*(?:(\d+)\s*(?:m|min|mins|minutes)?)?/.asciiOnlyDigits())
    {
      guard let hours = Double(match.1), hours * 60 <= Double(maximumMinutes) else { return nil }
      var extra = 0
      if let typed = match.2 {
        guard let minutes = Int(typed), minutes <= maximumMinutes else { return nil }
        extra = minutes
      }
      return inRange(Int((hours * 60).rounded()) + extra)
    }
    if let match = clean.wholeMatch(
      of: /(\d+)\s*(?:m|min|mins|minutes)?/.asciiOnlyDigits())
    {
      return Int(match.1).flatMap(inRange)
    }
    return nil
  }

  /// `minutes` if it's a length worth keeping (1 to `maximumMinutes`), else `nil`.
  static func inRange(_ minutes: Int) -> Int? {
    (1...maximumMinutes).contains(minutes) ? minutes : nil
  }

}

extension Journal {
  /// The reader's speed in words per minute (238 until changed).
  public func readingSpeed() throws -> Int {
    _ = changes
    return try settingsRecord()?.readingWordsPerMinute ?? ReadingTime.averageWordsPerMinute
  }

  /// Sets the speed and recomputes every book and article whose length wasn't typed by hand.
  public func setReadingSpeed(_ wordsPerMinute: Int) throws {
    let settings = try settingsRecordCreating()
    settings.readingWordsPerMinute = max(1, wordsPerMinute)
    for record in try context.fetch(FetchDescriptor<ItemRecord>()) {
      try recomputeLength(of: record)
    }
    try commit()
  }

  /// A book's page count (`nil` when out of range); the hours follow and a typed length is replaced.
  public func setPageCount(of itemID: UUID, to pages: Int?) throws {
    let record = try itemRecord(itemID)
    record.pageCount = pages.flatMap { (1...ReadingTime.maximumPages).contains($0) ? $0 : nil }
    record.lengthTypedByHand = false
    try recomputeLength(of: record)
    try commit()
  }

  /// An article's word count (`nil` when out of range); the minutes follow and a typed length is replaced.
  public func setWordCount(of itemID: UUID, to words: Int?) throws {
    let record = try itemRecord(itemID)
    record.wordCount = words.flatMap { (1...ReadingTime.maximumWords).contains($0) ? $0 : nil }
    record.lengthTypedByHand = false
    try recomputeLength(of: record)
    try commit()
  }

  /// A length typed by hand: kept as typed, never recomputed. `nil` clears it; an out-of-range
  /// length is dropped like zero.
  public func setDuration(of itemID: UUID, minutes: Int?) throws {
    let record = try itemRecord(itemID)
    record.durationMinutes = minutes.flatMap(ReadingTime.inRange)
    record.lengthTypedByHand = minutes != nil
    if minutes == nil { try recomputeLength(of: record) }
    try commit()
  }

  /// Recomputes a book's or article's minutes from its length, unless typed by hand.
  func recomputeLength(of record: ItemRecord) throws {
    let type = record.mediaTypeRaw.flatMap(MediaType.init(rawValue:))
    guard !record.lengthTypedByHand else { return }
    guard type == .book || type == .article else { return }
    if let minutes = ReadingTime.minutes(
      pages: type == .book ? record.pageCount : nil, words: record.wordCount,
      wordsPerMinute: try readingSpeed())
    {
      record.durationMinutes = minutes
    }
  }

  func settingsRecord() throws -> SettingsRecord? {
    var descriptor = FetchDescriptor<SettingsRecord>()
    descriptor.fetchLimit = 1
    return try context.fetch(descriptor).first
  }

  /// The settings record, inserted the first time a setting is changed.
  func settingsRecordCreating() throws -> SettingsRecord {
    if let record = try settingsRecord() { return record }
    let record = SettingsRecord()
    context.insert(record)
    return record
  }
}
