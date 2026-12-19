import Foundation

/// Which of an author's works are sold as books of their own, from Apple Books (iTunes Search
/// API, free, no key). Wikidata lists every essay, story and fragment an author wrote; a work
/// with little presence on Wikipedia counts as a book only when it's sold as one, so a short
/// story counts only if it came out as a book on its own.
///
/// Apple throttles hard (about 20 requests a minute, then 403s), so this asks once for the
/// author's whole catalogue and at most `maxTitleChecks` times for single titles.
actor AppleBooksCatalog {
  private let transport: any HTTPTransport
  private let author: String
  private let maxTitleChecks: Int
  private var catalogue: [String: Int]?
  private var checked: [String: Int?] = [:]
  /// Apple refused or failed once: ask no more for this collection (it throttles by blocking).
  private var unavailable = false

  init(transport: any HTTPTransport, author: String, maxTitleChecks: Int = 15) {
    self.transport = transport
    self.author = author
    self.maxTitleChecks = maxTitleChecks
  }

  /// Apple sells the book; `year` is its first release, `nil` when Apple gives no date.
  struct Sale: Equatable {
    let year: Int?
  }

  /// A release year for a book Apple sells without a date: later than any real year, so the
  /// earliest dated edition of a title wins.
  private static let yearUnknown = 9999

  /// Whether Apple sells one of these titles by this author, and since when.
  func sale(_ titles: [String]) async -> Sale? {
    let year = await earliestYear(titles)
    return year.map { Sale(year: $0 == Self.yearUnknown ? nil : $0) }
  }

  private func earliestYear(_ titles: [String]) async -> Int? {
    let keys = Set(titles.flatMap(WikidataWorks.lookupKeys))
    let all = await wholeCatalogue()
    if let year = Self.year(of: keys, in: all) { return year }
    // Not in the first 200 results (prolific or translated authors): ask for the title itself.
    guard let title = titles.first, checked.count < maxTitleChecks, !unavailable else { return nil }
    if let known = checked[title] { return known }
    let found = await search(term: "\(title) \(surname)", limit: 10)
    let year = Self.year(of: keys, in: found)
    checked[title] = year
    return year
  }

  /// Apple often drops a series prefix ("The Knights of Crystallia" for "Alcatraz Versus the
  /// Knights of Crystallia"): a title of three words or more ending the work's title counts.
  static func year(of keys: Set<String>, in sold: [String: Int]) -> Int? {
    if let exact = keys.lazy.compactMap({ sold[$0] }).min() { return exact }
    return sold.filter { title, _ in
      title.split(separator: " ").count >= 3
        && keys.contains { key in
          key.hasSuffix(" " + title)
            && key.dropLast(title.count + 1).split(separator: " ").count <= 3
        }
    }.values.min()
  }

  private var surname: String { TextMatch.surname(of: author) ?? author }

  private func wholeCatalogue() async -> [String: Int] {
    if let catalogue { return catalogue }
    let found = await search(term: author, limit: 200, byAuthor: true)
    catalogue = found
    return found
  }

  /// Title keys → the earliest release year, for books whose author is this one.
  private func search(term: String, limit: Int, byAuthor: Bool = false) async -> [String: Int] {
    var components = URLComponents(string: "https://itunes.apple.com/search")!
    components.queryItems =
      [
        URLQueryItem(name: "term", value: term), URLQueryItem(name: "media", value: "ebook"),
        URLQueryItem(name: "limit", value: String(limit)),
        URLQueryItem(name: "country", value: "US"),
      ] + (byAuthor ? [URLQueryItem(name: "attribute", value: "authorTerm")] : [])
    guard !unavailable else { return [:] }
    await AppleThrottle.shared.wait()
    guard let data = try? await transport.data(from: components.url!),
      let response = try? JSONDecoder().decode(Response.self, from: data)
    else {
      unavailable = true
      return [:]
    }
    var years: [String: Int] = [:]
    for book in response.results
    where TextMatch.names(book.artistName ?? "", surname: surname) {
      let year = book.releaseDate.flatMap { Int($0.prefix(4)) } ?? Self.yearUnknown
      for key in TitleKey.variants(book.trackName ?? "") {
        years[key] = min(years[key] ?? year, year)
      }
    }
    return years
  }

  private struct Response: Decodable {
    struct Book: Decodable {
      let trackName: String?
      let artistName: String?
      let releaseDate: String?
    }
    let results: [Book]
  }
}

/// Apple's search blocks a client that asks too often (about 20 requests a minute): requests
/// from the whole app keep at least three seconds apart.
actor AppleThrottle {
  static let shared = AppleThrottle()
  private var last = Date.distantPast
  static let gap: TimeInterval = 3

  func wait() async {
    let next = last.addingTimeInterval(Self.gap)
    last = max(Date(), next)
    let delay = next.timeIntervalSinceNow
    if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
  }
}
