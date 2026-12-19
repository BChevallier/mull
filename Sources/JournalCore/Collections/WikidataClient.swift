import Foundation

/// Wikidata as the collection engine reads it: free, CC0, no key. Which items point at a creator
/// or series comes from the search index (`haswbstatement:P50=Q…`, fast and paged), the items
/// themselves from `wbgetentities` in batches of 50. No SPARQL: its joins time out on prolific
/// authors (Dostoevsky has 300+ items, editions and chapters included).
struct WikidataClient: Sendable {
  let transport: any HTTPTransport

  /// Items carrying a statement, e.g. "P50=Q3335" (written by Orwell); at most `limit`.
  func items(with statement: String, limit: Int = 1500) async throws -> [String] {
    var ids: [String] = []
    var offset = 0
    while ids.count < limit {
      let page = try await get(
        FullText.self,
        [
          "action": "query", "list": "search", "srsearch": "haswbstatement:\(statement)",
          "srlimit": "500", "sroffset": String(offset), "srprop": "",
        ])
      ids += page.query.search.map(\.title)
      guard let next = page.continue?.sroffset else { break }
      offset = next
    }
    return Array(ids.prefix(limit))
  }

  /// Full-text search: items whose text holds the words, narrowed by statements in the text
  /// ("… haswbstatement:P31=Q11424" for films); at most `limit`, best first.
  func search(fullText text: String, limit: Int) async throws -> [String] {
    try await get(
      FullText.self,
      [
        "action": "query", "list": "search", "srsearch": text, "srlimit": String(limit),
        "srprop": "",
      ]
    ).query.search.map(\.title)
  }

  /// Name search: labels and aliases that start with the text.
  func search(_ text: String, limit: Int = 10) async throws -> [SearchHit] {
    try await get(
      NameSearch.self,
      [
        "action": "wbsearchentities", "search": text, "type": "item", "language": "en",
        "uselang": "en", "limit": String(limit),
      ]
    ).search
  }

  /// The items, 50 per request, requests in parallel.
  func entities(
    _ ids: [String], props: String = "claims|labels|aliases|sitelinks|descriptions",
    languages: [String]
  ) async throws -> [String: WikidataEntity] {
    let unique = Array(Set(ids)).sorted()
    let batches = stride(from: 0, to: unique.count, by: 50).map {
      Array(unique[$0..<min($0 + 50, unique.count)])
    }
    // Four requests at a time: Wikidata slows down clients that send many at once.
    var all: [String: WikidataEntity] = [:]
    for start in stride(from: 0, to: batches.count, by: 4) {
      let wave = batches[start..<min(start + 4, batches.count)]
      try await withThrowingTaskGroup(of: [String: WikidataEntity].self) { group in
        for batch in wave {
          group.addTask {
            try await get(
              Entities.self,
              [
                "action": "wbgetentities", "ids": batch.joined(separator: "|"), "props": props,
                "languages": languages.joined(separator: "|"),
              ]
            ).entities.filter { $0.value.missing == nil }
          }
        }
        for try await part in group { all.merge(part) { first, _ in first } }
      }
    }
    return all
  }

  /// English labels of items ("Q8261" → "novel"), for reading what kind of thing an item is.
  func englishLabels(_ ids: [String]) async throws -> [String: String] {
    guard !ids.isEmpty else { return [:] }
    return try await entities(ids, props: "labels", languages: ["en"])
      .compactMapValues { $0.labels["en"] }
  }

  /// One Wikidata API request, retried once when it fails or is refused (shared with the film
  /// search).
  func get<T: Decodable>(_ type: T.Type, _ query: [String: String]) async throws -> T {
    var components = URLComponents(string: "https://www.wikidata.org/w/api.php")!
    components.queryItems =
      query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
      + [URLQueryItem(name: "format", value: "json")]
    // One retry after a pause: a slow or failed request, or a refusal ("ratelimited"), shouldn't
    // sink a whole collection. An answer that's simply not what's expected isn't asked again.
    var data: Data
    do {
      data = try await transport.data(from: components.url!)
    } catch {
      try await Task.sleep(for: .seconds(2))
      data = try await transport.data(from: components.url!)
    }
    if (try? JSONDecoder().decode(Refusal.self, from: data)) != nil {
      try await Task.sleep(for: .seconds(2))
      data = try await transport.data(from: components.url!)
    }
    return try JSONDecoder().decode(T.self, from: data)
  }

  struct SearchHit: Decodable, Sendable {
    struct Match: Decodable, Sendable { let text: String? }
    let id: String
    let label: String?
    let description: String?
    /// The label or alias the text matched.
    var match: Match? = nil
  }

  private struct NameSearch: Decodable { let search: [SearchHit] }
  /// Wikidata's answer when it refuses: `{"error": {"code": "ratelimited", …}}`.
  private struct Refusal: Decodable {
    struct Details: Decodable { let code: String }
    let error: Details
  }

  private struct FullText: Decodable {
    struct Query: Decodable {
      struct Page: Decodable { let title: String }
      let search: [Page]
    }
    struct Continue: Decodable { let sroffset: Int? }
    let query: Query
    let `continue`: Continue?
  }

  private struct Entities: Decodable { let entities: [String: WikidataEntity] }
}

/// One Wikidata item, reduced to what the collection rules read.
struct WikidataEntity: Decodable, Sendable {
  let id: String
  let missing: String?
  /// Language code → label.
  let labels: [String: String]
  let aliases: [String: [String]]
  let descriptions: [String: String]
  /// How many Wikipedias have an article on it: how well known it is.
  let wikipediaCount: Int
  private let claims: [String: [Statement]]

  struct Statement: Decodable, Sendable {
    let value: Value?
    /// The "series ordinal" qualifier (P1545): "2", "2.5".
    let ordinal: Double?

    private struct Snak: Decodable { let datavalue: Value? }
    private enum Keys: String, CodingKey { case mainsnak, qualifiers }

    init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: Keys.self)
      value = try container.decodeIfPresent(Snak.self, forKey: .mainsnak)?.datavalue
      let qualifiers =
        (try? container.decodeIfPresent([String: [Snak]].self, forKey: .qualifiers)) ?? nil
      ordinal =
        qualifiers?["P1545"]?.lazy.compactMap {
          if case .string(let text) = $0.datavalue { Double(text) } else { nil }
        }.first
    }
  }

  enum Value: Decodable, Sendable {
    case string(String)
    case item(String)
    case time(String)
    case quantity(amount: Double, unit: String)
    case text(String, language: String)
    case other

    private struct Raw: Decodable {
      let type: String
      let value: Inner
    }
    private struct Inner: Decodable {
      var string: String?
      var id: String?
      var time: String?
      var amount: String?
      var unit: String?
      var text: String?
      var language: String?

      init(from decoder: Decoder) throws {
        if let text = try? decoder.singleValueContainer().decode(String.self) {
          string = text
          return
        }
        let keyed = try decoder.container(keyedBy: Keys.self)
        id = try keyed.decodeIfPresent(String.self, forKey: .id)
        time = try keyed.decodeIfPresent(String.self, forKey: .time)
        amount = try keyed.decodeIfPresent(String.self, forKey: .amount)
        unit = try keyed.decodeIfPresent(String.self, forKey: .unit)
        text = try keyed.decodeIfPresent(String.self, forKey: .text)
        language = try keyed.decodeIfPresent(String.self, forKey: .language)
      }
      enum Keys: String, CodingKey { case id, time, amount, unit, text, language }
    }

    init(from decoder: Decoder) throws {
      guard let raw = try? Raw(from: decoder) else {
        self = .other
        return
      }
      switch raw.type {
      case "string", "external-id", "commonsMedia":
        self = raw.value.string.map(Value.string) ?? .other
      case "wikibase-entityid": self = raw.value.id.map(Value.item) ?? .other
      case "time": self = raw.value.time.map(Value.time) ?? .other
      case "quantity":
        let amount = Double((raw.value.amount ?? "").replacingOccurrences(of: "+", with: ""))
        self = amount.map { .quantity(amount: $0, unit: raw.value.unit ?? "") } ?? .other
      case "monolingualtext":
        self = .text(raw.value.text ?? "", language: raw.value.language ?? "")
      default: self = .other
      }
    }
  }

  private enum Keys: String, CodingKey {
    case id, missing, labels, aliases, descriptions, sitelinks, claims
  }
  private struct LanguageValue: Decodable { let value: String }
  private struct Ignored: Decodable {}

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: Keys.self)
    id = try container.decode(String.self, forKey: .id)
    missing = try container.decodeIfPresent(String.self, forKey: .missing)
    labels =
      (try container.decodeIfPresent([String: LanguageValue].self, forKey: .labels) ?? [:])
      .mapValues(\.value)
    aliases =
      (try container.decodeIfPresent([String: [LanguageValue]].self, forKey: .aliases) ?? [:])
      .mapValues { $0.map(\.value) }
    descriptions =
      (try container.decodeIfPresent([String: LanguageValue].self, forKey: .descriptions) ?? [:])
      .mapValues(\.value)
    let sites = try container.decodeIfPresent([String: Ignored].self, forKey: .sitelinks)
    wikipediaCount = (sites ?? [:]).keys.filter(Self.isWikipedia).count
    claims = try container.decodeIfPresent([String: [Statement]].self, forKey: .claims) ?? [:]
  }

  /// "enwiki", "dewiki"… but not Commons, Wikispecies, Wikisource ("enwikisource") and the like.
  static func isWikipedia(_ site: String) -> Bool {
    site.hasSuffix("wiki")
      && ![
        "commonswiki", "specieswiki", "wikidatawiki", "metawiki", "mediawikiwiki", "sourceswiki",
      ]
      .contains(site)
  }

  func has(_ property: String) -> Bool { !(claims[property] ?? []).isEmpty }

  func ids(_ property: String) -> [String] {
    (claims[property] ?? []).compactMap { if case .item(let id) = $0.value { id } else { nil } }
  }

  func strings(_ property: String) -> [String] {
    (claims[property] ?? []).compactMap {
      switch $0.value {
      case .string(let text): text
      case .text(let text, _): text
      default: nil
      }
    }
  }

  /// The series ordinal on this item's "part of the series" statement for that series.
  func ordinal(inSeries series: String) -> Double? {
    (claims["P179"] ?? []).first { if case .item(series) = $0.value { true } else { false } }?
      .ordinal
  }

  /// Parts listed on this item ("has parts", P527) with their ordinals.
  var numberedParts: [(id: String, ordinal: Double?)] {
    (claims["P527"] ?? []).compactMap {
      if case .item(let id) = $0.value { (id, $0.ordinal) } else { nil }
    }
  }

  /// The earliest publication date (P577) as a fractional year (2020.84 for early November), so
  /// works of the same year keep their order.
  var published: Double? {
    (claims["P577"] ?? []).compactMap {
      guard case .time(let time) = $0.value else { return nil }
      return Self.fractionalYear(time)
    }.min()
  }

  /// Its inception (P571), for works that record when they were made but not published.
  var founded: Double? {
    (claims["P571"] ?? []).compactMap {
      guard case .time(let time) = $0.value else { return nil }
      return Self.fractionalYear(time)
    }.min()
  }

  static func fractionalYear(_ time: String) -> Double? {
    // "+2020-11-17T00:00:00Z"; month and day are 00 when unknown.
    let digits = time.drop { $0 == "+" }.split(separator: "-")
    // A year far outside history is a typo; it would overflow `Int` when turned into one.
    guard digits.count >= 3, let year = Double(digits[0]), abs(year) < 1_000_000 else {
      return nil
    }
    let month = Double(digits[1]) ?? 0
    let day = Double(digits[2].prefix(2)) ?? 0
    return year + month / 13 + day / 400
  }

  /// A length in minutes, whatever the unit (Wikidata gives minutes, seconds or hours). `nil`
  /// when it isn't a real length (zero, negative, a million minutes or more), so rounding it to
  /// an `Int` is always safe.
  var minutes: Double? {
    for statement in claims["P2047"] ?? [] {
      guard case .quantity(let amount, let unit) = statement.value else { continue }
      let minutes: Double
      switch unit.split(separator: "/").last.map(String.init) {
      case "Q11574": minutes = amount / 60
      case "Q25235": minutes = amount * 60
      default: minutes = amount
      }
      return minutes.isFinite && minutes > 0 && minutes < 1_000_000 ? minutes : nil
    }
    return nil
  }

  /// Every title it answers to: labels in every fetched language, aliases, its title (P1476).
  var allTitles: [String] {
    var seen = Set<String>()
    return (Array(labels.values) + aliases.values.flatMap { $0 } + strings("P1476")).filter {
      seen.insert($0).inserted
    }
  }

  /// The label in the first of these languages that has one.
  func label(in languages: [String]) -> String? {
    languages.lazy.compactMap { labels[$0] }.first
  }
}
