import Foundation
import SwiftData

extension ItemRecord {
  var tags: [String] {
    get { tagsRaw.split(separator: "\n").map(String.init) }
    set { tagsRaw = newValue.joined(separator: "\n") }
  }
}

extension Journal {
  /// At most this many tags are suggested at once.
  public static let maxTagSuggestions = 5

  /// Tags already used, most used first, matching `prefix` case-insensitively, leaving out
  /// those the entry has (`besides`, whatever their case). Five at most.
  public func tagSuggestions(for prefix: String, besides: [String] = []) throws -> [String] {
    let wanted = prefix.trimmingCharacters(in: .whitespaces).lowercased()
    let had = Set(besides.map { $0.lowercased() })
    let counts = try tagCounts()
    return Array(
      counts.keys
        .filter { wanted.isEmpty || $0.lowercased().hasPrefix(wanted) }
        .filter { !had.contains($0.lowercased()) }
        .sorted { (counts[$0]!, $1.lowercased()) > (counts[$1]!, $0.lowercased()) }
        .prefix(Self.maxTagSuggestions))
  }

  /// Trims, collapses spaces, drops empty and duplicate tags, and reuses an existing tag's
  /// spelling ("strategy" becomes "Strategy" if that's what was used before).
  func normalisedTags(_ tags: [String]) throws -> [String] {
    let existing = Dictionary(
      try tagCounts().keys.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    var seen = Set<String>()
    return tags.compactMap { raw in
      let tag = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      guard !tag.isEmpty, seen.insert(tag.lowercased()).inserted else { return nil }
      return existing[tag.lowercased()] ?? tag
    }
  }

  private func tagCounts() throws -> [String: Int] {
    _ = changes
    if let kept = derived.tagCounts { return kept }
    var counts: [String: Int] = [:]
    for record in try context.fetch(FetchDescriptor<ItemRecord>()) {
      for tag in record.tags { counts[tag, default: 0] += 1 }
    }
    derived.tagCounts = counts
    return counts
  }
}
