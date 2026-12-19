import Foundation
import SwiftData

/// One block of the gallery: a month, the "Highlights from the past" row, or the rest of a month
/// that the highlights row interrupted.
public struct GallerySection: Identifiable, Equatable, Sendable {
  public enum Kind: Equatable, Sendable {
    case month(Date)
    case highlights
    case monthContinued(Date)

    /// A short name for tests and debugging.
    public var label: String {
      switch self {
      case .month: "month"
      case .highlights: "highlights"
      case .monthContinued: "month-continued"
      }
    }
  }

  public let kind: Kind
  public let items: [LoggedItem]
  /// For month sections: how many items and minutes the whole month holds.
  public let totalCount: Int
  public let totalMinutes: Int

  public var id: String {
    switch kind {
    case .month(let date): "month-\(date.timeIntervalSince1970)"
    case .highlights: "highlights"
    case .monthContinued(let date): "more-\(date.timeIntervalSince1970)"
    }
  }
}

extension Journal {
  /// Highlights must be at least this old, so they never repeat the newest rows.
  public static let highlightMinimumAge: TimeInterval = 30 * 86_400
  /// The highlights row is re-picked once per window and stays put within it.
  public static let highlightWindow: TimeInterval = 6 * 3_600
  public static let highlightMinimumRating = 4

  /// `count` random items rated 4★ or more and older than 30 days. Stable within each 6-hour
  /// window, different in the next. Empty when there aren't enough to fill the row.
  public func highlights(count: Int) throws -> [LoggedItem] {
    _ = changes
    guard count > 0 else { return [] }
    let cutoff = now().addingTimeInterval(-Self.highlightMinimumAge)
    let minimum = Self.highlightMinimumRating
    let candidates = try context.fetch(
      FetchDescriptor<ItemRecord>(
        predicate: #Predicate { $0.loggedAt <= cutoff && ($0.rating ?? 0) >= minimum },
        sortBy: [SortDescriptor(\.loggedAt)])
    ).map(LoggedItem.init)
    guard candidates.count >= count else { return [] }

    let window = UInt64(max(0, now().timeIntervalSince1970 / Self.highlightWindow))
    var generator = SeededGenerator(seed: window)
    return Array(candidates.shuffled(using: &generator).prefix(count))
  }

  /// The gallery, newest first, in month sections. With `columns` cards per row, the
  /// highlights row comes right after the first row.
  public func gallery(columns: Int, mediaType: MediaType? = nil) throws -> [GallerySection] {
    _ = changes
    let key = DerivedCache.GalleryKey(columns: columns, mediaType: mediaType)
    if let kept = derived.galleries[key] { return kept }
    let sections = try buildGallery(columns: columns, mediaType: mediaType)
    derived.galleries[key] = sections
    return sections
  }

  private func buildGallery(columns: Int, mediaType: MediaType?) throws -> [GallerySection] {
    let items = try items(mediaType: mediaType)
    // Highlights belong to the whole library, so a media filter hides them.
    let highlights = mediaType == nil ? try highlights(count: columns) : []
    let counted = countedMinutes(try self.items())
    let months = Dictionary(grouping: items) { monthStart(of: $0.loggedAt) }

    var sections: [GallerySection] = []
    var shown = 0
    var highlightsPlaced = highlights.isEmpty
    for month in months.keys.sorted(by: >) {
      let monthItems = months[month] ?? []
      let totals = (monthItems.count, monthItems.compactMap { counted[$0.id] }.reduce(0, +))
      var remaining = monthItems[...]
      var kind = GallerySection.Kind.month(month)
      while !remaining.isEmpty {
        let room = highlightsPlaced ? remaining.count : max(0, columns - shown)
        if room == 0 {
          sections.append(
            GallerySection(kind: .highlights, items: highlights, totalCount: 0, totalMinutes: 0))
          highlightsPlaced = true
          if case .month(let date) = kind { kind = .monthContinued(date) }
          continue
        }
        let chunk = remaining.prefix(room)
        sections.append(
          GallerySection(
            kind: kind, items: Array(chunk), totalCount: totals.0, totalMinutes: totals.1))
        shown += chunk.count
        remaining = remaining.dropFirst(chunk.count)
        if case .month(let date) = kind { kind = .monthContinued(date) }
      }
    }
    return sections
  }

  /// Minutes taken in per medium during the calendar year containing `date`. Media without any
  /// known duration are absent.
  public func minutesByMedia(inYearOf date: Date) throws -> [MediaType: Int] {
    guard let year = calendar.dateInterval(of: .year, for: date) else { return [:] }
    var totals: [MediaType: Int] = [:]
    let all = try items()
    let counted = countedMinutes(all)
    for item in all where year.contains(item.loggedAt) {
      guard let type = item.mediaType, let minutes = counted[item.id] else { continue }
      totals[type, default: 0] += minutes
    }
    return totals
  }

  private func monthStart(of date: Date) -> Date {
    calendar.dateInterval(of: .month, for: date)?.start ?? date
  }
}

/// SplitMix64: a small, fast generator that's deterministic for a given seed (unlike the
/// system generator), so a window's highlights are reproducible.
struct SeededGenerator: RandomNumberGenerator {
  private var state: UInt64

  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
