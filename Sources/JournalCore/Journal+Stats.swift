import Foundation

/// Which stretch of time the Stats tab covers.
public enum StatsPeriod: String, CaseIterable, Sendable {
  case thisMonth, thisYear, allTime
}

/// How the time chart is split: days for this month, months otherwise.
public enum BarUnit: Sendable {
  case day, month
}

/// One bar (a day or a month): minutes per medium (media without a known length are absent).
public struct StatsBar: Identifiable, Equatable, Sendable {
  public let start: Date
  public let minutes: [MediaType: Int]
  public var id: Date { start }
  public var total: Int { minutes.values.reduce(0, +) }
}

/// Everything the Stats tab shows. Lengths are in minutes.
public struct Stats: Equatable, Sendable {
  public let totalMinutes: Int
  public let entryCount: Int
  /// Entries counted but not summed, because their length is unknown.
  public let entriesWithoutLength: Int
  public let minutesByMedia: [MediaType: Int]
  /// Oldest first, empty days or months included.
  public let bars: [StatsBar]
  public let barUnit: BarUnit
  /// Share of entries with at least one written takeaway; `nil` without entries.
  public let reflectionRate: Double?
  /// Stars → number of entries (unrated entries are absent).
  public let ratingCounts: [Int: Int]
  /// The focused medium's details, when one was asked for.
  public let breakdown: MediumBreakdown?
}

/// One medium in detail.
public struct MediumBreakdown: Equatable, Sendable {
  public let mediaType: MediaType
  /// Short to very long, in the medium's own unit (pages for books, minutes otherwise).
  public let lengthBuckets: [LengthBucket]
  public let entriesWithoutLength: Int
  public let averageMinutes: Int?
  /// Books only.
  public let averagePages: Int?
  /// Most hours first, at most five.
  public let topCreators: [CreatorShare]
  /// Books only.
  public let fiction: FictionSplit?
  /// Podcasts only, most hours first; `name == nil` is "Unknown" and comes last.
  public let genres: [GenreShare]
  public let reflectionRate: Double?
  public let averageRating: Double?
}

/// `lowerBound..<upperBound` in pages (books) or minutes; `upperBound == nil` is open-ended.
public struct LengthBucket: Equatable, Sendable {
  public let lowerBound: Int
  public let upperBound: Int?
  public let count: Int
  /// Share of the medium's entries that have a length.
  public let share: Double
}

public struct CreatorShare: Equatable, Sendable {
  public let name: String
  public let minutes: Int
  public let entries: Int
  /// Share of the medium's hours.
  public let share: Double
}

/// Book minutes by fiction, non-fiction and books not known to be either.
public struct FictionSplit: Equatable, Sendable {
  public let fictionMinutes: Int
  public let nonFictionMinutes: Int
  public let unknownMinutes: Int

  private var total: Double {
    Double(max(1, fictionMinutes + nonFictionMinutes + unknownMinutes))
  }
  public var fictionShare: Double { Double(fictionMinutes) / total }
  public var nonFictionShare: Double { Double(nonFictionMinutes) / total }
  public var unknownShare: Double { Double(unknownMinutes) / total }
}

public struct GenreShare: Equatable, Sendable {
  public let name: String?
  public let minutes: Int
  /// Share of the medium's hours.
  public let share: Double
}

extension MediaType {
  /// Where one length bucket ends and the next starts (pages for books, minutes otherwise).
  public var lengthThresholds: [Int] {
    switch self {
    case .book: [200, 400, 700]
    case .podcastEpisode: [30, 60, 121]
    case .video: [10, 30, 60]
    case .article: [5, 15, 30]
    case .film: [90, 120, 150]
    case .series: [30, 45, 60]  // an episode's length
    }
  }

  /// Books are measured in pages; the rest in minutes.
  public var measuresLengthInPages: Bool { self == .book }
}

extension Journal {
  /// The minutes each entry adds to totals: its length, where it has one.
  func countedMinutes(_ all: [LoggedItem]) -> [UUID: Int] {
    Dictionary(
      uniqueKeysWithValues: all.compactMap { item in item.durationMinutes.map { (item.id, $0) } })
  }

  public func stats(period: StatsPeriod, mediaType: MediaType? = nil) throws -> Stats {
    let today = now()
    let range = try dateRange(of: period, today: today)
    let all = try items()
    let counted = countedMinutes(all)
    let entries = all.filter { range.contains($0.loggedAt) }

    var byMedia: [MediaType: Int] = [:]
    let unit: BarUnit = period == .thisMonth ? .day : .month
    let component: Calendar.Component = unit == .day ? .day : .month
    func barStart(_ date: Date) -> Date {
      calendar.dateInterval(of: component, for: date)?.start ?? date
    }
    var byBar: [Date: [MediaType: Int]] = [:]
    for entry in entries {
      guard let type = entry.mediaType, let minutes = counted[entry.id] else { continue }
      byMedia[type, default: 0] += minutes
      byBar[barStart(entry.loggedAt), default: [:]][type, default: 0] += minutes
    }

    var bars: [StatsBar] = []
    var start = barStart(range.lowerBound)
    while start <= today {
      bars.append(StatsBar(start: start, minutes: byBar[start] ?? [:]))
      start = calendar.date(byAdding: component, value: 1, to: start)!
    }

    var ratings: [Int: Int] = [:]
    for rating in entries.compactMap(\.rating) { ratings[rating, default: 0] += 1 }

    let reflected = try entries.filter { try hasWrittenTakeaway($0.id) }.count

    return Stats(
      totalMinutes: entries.compactMap { counted[$0.id] }.reduce(0, +),
      entryCount: entries.count,
      entriesWithoutLength: entries.filter { $0.durationMinutes == nil }.count,
      minutesByMedia: byMedia,
      bars: bars,
      barUnit: unit,
      reflectionRate: entries.isEmpty ? nil : Double(reflected) / Double(entries.count),
      ratingCounts: ratings,
      breakdown: try mediaType.map { type in
        try breakdown(
          of: type, entries: entries.filter { $0.mediaType == type }, counted: counted)
      })
  }

  private func breakdown(
    of type: MediaType, entries: [LoggedItem], counted: [UUID: Int]
  ) throws -> MediumBreakdown {
    let lengths = entries.compactMap {
      type.measuresLengthInPages ? $0.pageCount : $0.durationMinutes
    }
    let bounds = [0] + type.lengthThresholds
    let buckets = bounds.indices.map { index in
      let lower = bounds[index]
      let upper = index + 1 < bounds.count ? bounds[index + 1] : nil
      let count = lengths.filter { $0 >= lower && (upper == nil || $0 < upper!) }.count
      return LengthBucket(
        lowerBound: lower, upperBound: upper, count: count,
        share: lengths.isEmpty ? 0 : Double(count) / Double(lengths.count))
    }
    func average(_ values: [Int]) -> Int? {
      values.isEmpty ? nil : Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    var creators: [String: (minutes: Int, entries: Int)] = [:]
    for entry in entries {
      guard let name = entry.creator else { continue }
      creators[name, default: (0, 0)].minutes += counted[entry.id] ?? 0
      creators[name, default: (0, 0)].entries += 1
    }
    let mediumMinutes = Double(
      max(1, entries.compactMap { counted[$0.id] }.reduce(0, +)))
    let top =
      creators
      .map {
        CreatorShare(
          name: $0.key, minutes: $0.value.minutes, entries: $0.value.entries,
          share: Double($0.value.minutes) / mediumMinutes)
      }
      .sorted { ($0.minutes, $0.entries, $1.name) > ($1.minutes, $1.entries, $0.name) }
      .prefix(5)

    var fiction: FictionSplit?
    if type == .book {
      func minutes(_ flag: Bool?) -> Int {
        entries.filter { $0.isFiction == flag }.compactMap(\.durationMinutes).reduce(0, +)
      }
      fiction = FictionSplit(
        fictionMinutes: minutes(true), nonFictionMinutes: minutes(false),
        unknownMinutes: minutes(nil))
    }

    var genres: [GenreShare] = []
    if type == .podcastEpisode {
      var byGenre: [String?: Int] = [:]
      for entry in entries { byGenre[entry.genre, default: 0] += entry.durationMinutes ?? 0 }
      genres = byGenre.map {
        GenreShare(name: $0.key, minutes: $0.value, share: Double($0.value) / mediumMinutes)
      }
      .sorted { a, b in
        if (a.name == nil) != (b.name == nil) { return b.name == nil }
        return (a.minutes, b.name ?? "") > (b.minutes, a.name ?? "")
      }
    }

    let ratings = entries.compactMap(\.rating)
    let reflected = try entries.filter { try hasWrittenTakeaway($0.id) }.count
    return MediumBreakdown(
      mediaType: type,
      lengthBuckets: buckets,
      entriesWithoutLength: entries.count - lengths.count,
      averageMinutes: average(entries.compactMap(\.durationMinutes)),
      averagePages: type == .book ? average(entries.compactMap(\.pageCount)) : nil,
      topCreators: Array(top),
      fiction: fiction,
      genres: genres,
      reflectionRate: entries.isEmpty ? nil : Double(reflected) / Double(entries.count),
      averageRating: ratings.isEmpty
        ? nil : Double(ratings.reduce(0, +)) / Double(ratings.count))
  }

  func hasWrittenTakeaway(_ itemID: UUID) throws -> Bool {
    try savedReflection(for: itemID).fields.contains {
      $0.kind == .takeaway && !$0.answer.isBlank
    }
  }

  private func dateRange(of period: StatsPeriod, today: Date) throws -> ClosedRange<Date> {
    switch period {
    case .thisMonth:
      return monthStart(today)...today
    case .thisYear:
      return (calendar.dateInterval(of: .year, for: today)?.start ?? today)...today
    case .allTime:
      let oldest = try items().map(\.loggedAt).min() ?? today
      return min(oldest, today)...today
    }
  }

  private func monthStart(_ date: Date) -> Date {
    calendar.dateInterval(of: .month, for: date)?.start ?? date
  }

}
