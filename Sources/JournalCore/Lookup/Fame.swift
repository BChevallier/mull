import Foundation

/// How well known a search hit is, as one value from 0 to 1 whatever its source, so
/// a famous film and an obscure book of the same title can be weighed against each other.
enum Fame {
  /// Open Library readers + editions at which a book counts as fully famous (a classic: 5,000).
  static let famousBook = 5000.0
  /// Apple Books ratings at which a book counts as fully famous (Dostoevsky's main edition: 1,809).
  static let famousOnAppleBooks = 2000.0
  /// Wikipedias at which a film counts as fully famous.
  static let famousFilm = 100.0
  /// A source's first hit when it gives no number (Apple's podcasts, YouTube), and how much each
  /// next one loses.
  static let firstInOrder = 0.5
  static let stepInOrder = 0.08
  /// The least: a hit its source measures and finds nothing for, or far down an order.
  static let least = 0.1

  /// The hits of one source's answer, in its order, each with its fame. Shows and the rest are
  /// placed apart: Apple's answer is up to 3 shows, then the episodes.
  static func rated(_ hits: [Candidate]) -> [Candidate] {
    var places: [Bool: Int] = [:]
    return hits.map { hit in
      var rated = hit
      rated.fame = of(hit, place: places[hit.isPodcastShow, default: 0])
      places[hit.isPodcastShow, default: 0] += 1
      return rated
    }
  }

  static func of(_ hit: Candidate, place: Int) -> Double {
    switch hit.source {
    case .openLibrary: return hit.popularity.map { logScale($0, famous: famousBook) } ?? least
    case .appleBooks:
      return hit.popularity.map { logScale($0, famous: famousOnAppleBooks) } ?? least
    case .wikidata: return hit.popularity.map { logScale($0, famous: famousFilm) } ?? least
    case .tvmaze: return hit.popularity.map { min(1, max(0, $0 / 100)) } ?? least
    default: return max(least, firstInOrder - stepInOrder * Double(place))
    }
  }

  /// 0 for nothing, 1 at `famous` and above: each tenfold counts the same.
  private static func logScale(_ value: Double, famous: Double) -> Double {
    min(1, max(least, log10(1 + value) / log10(1 + famous)))
  }
}
