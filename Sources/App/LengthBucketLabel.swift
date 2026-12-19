import Foundation

/// A Stats length bucket's label: "< 200 pages", "200–399 pages", "≥ 700 pages" for books;
/// "under 30 min", "1 h–2 h", "over 2 h" for the rest. `from..<to` in pages or minutes;
/// `to == nil` is open-ended.
enum LengthBucketLabel {
  static func text(from lower: Int, to upper: Int?, inPages pages: Bool) -> String {
    func amount(_ value: Int) -> String {
      pages ? String(localized: "\(value) pages") : Theme.duration(value)
    }
    guard lower > 0 else {
      if pages { return "< \(amount(upper ?? 0))" }
      return String(localized: "under \(amount(upper ?? 0))")
    }
    guard let upper else {
      if pages { return "≥ \(amount(lower))" }
      // Podcasts: "over 2 h" (the bucket starts at 121 min); otherwise "1 h or more".
      if (lower - 1) % 60 == 0 {
        return String(localized: "over \(amount(lower - 1))")
      }
      return String(localized: "\(amount(lower)) or more")
    }
    if pages { return String(localized: "\(lower)–\(upper - 1) pages") }
    if upper - 1 < 60 { return String(localized: "\(lower)–\(upper - 1) min") }
    return "\(Theme.duration(lower))–\(Theme.duration(upper - 1))"
  }
}
