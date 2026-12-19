import Foundation

/// Films from Wikidata: free, no key, CC0 (any use). Wikidata says what each hit is ("1957 film
/// directed by Sidney Lumet"), its year, director and length, and the film's iTunes IDs. The
/// poster is a public-domain one from Wikimedia Commons where there is one (mostly older
/// films); otherwise Apple's, looked up by that ID (Apple's search stopped finding most films
/// in 2026, but lookup by ID still works) and shown with Apple's store link; otherwise none
/// (the lettered sleeve).
public struct WikidataFilmSource: MetadataSource {
  public var media: Set<MediaType> { [.film] }
  private let transport: any HTTPTransport
  private let country: String
  private let limit: Int

  public init(
    transport: any HTTPTransport = URLSessionTransport(),
    country: String = Locale.current.region?.identifier ?? "US",
    limit: Int = 6
  ) {
    self.transport = transport
    self.country = country
    self.limit = limit
  }

  public func search(_ text: String) async throws -> [Candidate] {
    // 1. What matches, keeping only films. The name search finds names that start with what
    //    was typed (the description says it's a film: "1997 television film"); a full-text
    //    search among films adds those with the words further in ("The Hunger Games: Sunrise
    //    on the Reaping"). The name search alone still answers when full text fails.
    let wikidata = WikidataClient(transport: transport)
    async let byName = wikidata.search(text, limit: 20)
    async let byWords = try? wikidata.search(fullText: "\(text) \(Self.filmKinds)", limit: limit)
    let nameHits = try await byName.filter {
      $0.description?.localizedCaseInsensitiveContains("film") == true
    }
    let worded = (await byWords)?
      .filter { id in !nameHits.contains { $0.id == id } }
      .map { WikidataClient.SearchHit(id: $0, label: nil, description: nil) }
    let found = (nameHits + (worded ?? [])).prefix(limit)
    guard !found.isEmpty else { return [] }
    // 2. Their name, year, director, length, iTunes IDs and posters.
    let films = try await wikidata.entities(
      found.map(\.id), props: "claims|descriptions|labels|aliases|sitelinks",
      languages: ["en", "fr", "de", "mul"])
    // Pornographic films aren't offered ("breaking bad" found a porn parody).
    let hits = found.filter { films[$0.id].map(Self.isPornographic) != true }
      .map { hit in
        WikidataClient.SearchHit(
          id: hit.id, label: hit.label ?? films[hit.id]?.labels["en"],
          description: hit.description ?? films[hit.id]?.descriptions["en"], match: hit.match)
      }
    // The description usually names the director ("1957 film directed by Sidney Lumet");
    // only the others need a second request.
    let named = Dictionary(
      hits.compactMap { hit in
        hit.description.flatMap(Self.director(inDescription:)).map { (hit.id, $0) }
      },
      uniquingKeysWith: { first, _ in first })
    let directorIDs = hits.filter { named[$0.id] == nil }
      .compactMap { films[$0.id]?.ids("P57").first }
    let directors = (try? await wikidata.englishLabels(directorIDs)) ?? [:]
    // 3. A free poster from Commons where there is one; Apple's artwork and store page, by
    //    ID, for the rest (the local store first, then the US one).
    let posters = hits.reduce(into: [String: URL]()) { posters, hit in
      posters[hit.id] = films[hit.id].flatMap(Self.commonsPoster)
    }
    let appleIDs = hits.filter { posters[$0.id] == nil }
      .flatMap { films[$0.id]?.strings("P6398") ?? [] }
    let apple = await appleFilms(appleIDs)

    return hits.map { hit in
      let film = films[hit.id]
      let poster = posters[hit.id]
      let store =
        poster == nil ? film?.strings("P6398").lazy.compactMap { apple[$0] }.first : nil
      return Candidate(
        title: hit.label ?? text,
        creator: named[hit.id] ?? film?.ids("P57").first.flatMap { directors[$0] },
        mediaType: .film,
        year: film?.published.map { Int($0) },
        coverURL: poster ?? store?.artwork,
        sourceURL: store?.page ?? URL(string: "https://www.wikidata.org/wiki/\(hit.id)"),
        externalID: SourceID.wikidata.id(hit.id),
        durationMinutes: film?.minutes.map { Int($0.rounded()) },
        // How many Wikipedias have an article on it: the famous one among namesakes.
        popularity: film.map { Double($0.wikipediaCount) },
        alsoKnownAs: Self.names(film, matched: hit.match?.text, besides: hit.label))
    }
  }

  /// What the full-text search keeps: films, television films, animated films, animated
  /// feature films and documentaries (Wikidata's "instance of").
  static let filmKinds =
    "haswbstatement:P31=Q11424|P31=Q506240|P31=Q202866|P31=Q29168811|P31=Q93204"

  /// The other names it may have been found by: the one the search matched, its labels in
  /// mull's languages and its aliases, besides its title.
  private static func names(
    _ film: WikidataEntity?, matched: String?, besides title: String?
  ) -> [String] {
    let names = [matched].compactMap { $0 } + (film?.allTitles ?? [])
    return Array(Set(names).subtracting([title].compactMap { $0 })).sorted()
  }

  /// Wikidata's "pornographic film" (Q185529), as its genre or as what it is.
  static func isPornographic(_ film: WikidataEntity) -> Bool {
    (film.ids("P136") + film.ids("P31")).contains("Q185529")
  }

  /// "1957 film directed by Sidney Lumet", "2023 film by Christopher Nolan" → the director.
  static func director(inDescription text: String) -> String? {
    guard let match = text.firstMatch(of: /\bfilm (?:directed )?by ([^,;(]+)$/) else { return nil }
    return String(match.output.1).trimmingCharacters(in: .whitespaces)
  }

  // MARK: Apple, by ID

  private struct AppleFilm {
    let artwork: URL?
    let page: URL?
  }

  private func appleFilms(_ ids: [String]) async -> [String: AppleFilm] {
    guard !ids.isEmpty else { return [:] }
    var found: [String: AppleFilm] = [:]
    for store in country == "US" ? ["US"] : [country, "US"] {
      let missing = ids.filter { found[$0] == nil }
      guard !missing.isEmpty else { break }
      var components = URLComponents(string: "https://itunes.apple.com/lookup")!
      components.queryItems = [
        URLQueryItem(name: "id", value: missing.joined(separator: ",")),
        URLQueryItem(name: "country", value: store),
      ]
      guard let data = try? await transport.data(from: components.url!),
        let lookup = try? JSONDecoder().decode(AppleLookup.self, from: data)
      else { continue }
      for film in lookup.results {
        guard let id = film.trackId else { continue }
        found[String(id)] = AppleFilm(
          artwork: film.artworkUrl100.flatMap {
            URL(string: $0.replacingOccurrences(of: "100x100bb", with: "600x600bb"))
          },
          page: film.trackViewUrl.flatMap(URL.init(string:)))
      }
    }
    return found
  }

  private struct AppleLookup: Decodable {
    struct Film: Decodable {
      let trackId: Int?
      let artworkUrl100: String?
      let trackViewUrl: String?
    }
    let results: [Film]
  }

  /// A poster on Commons (only free ones are there): the film-poster property, or its image
  /// when the file is a poster (not a logo or a still).
  static func commonsPoster(_ film: WikidataEntity) -> URL? {
    let file =
      film.strings("P3383").first
      ?? film.strings("P18").first { $0.localizedCaseInsensitiveContains("poster") }
    return file.flatMap(commonsFile)
  }

  /// A Commons file's address, 600 px wide.
  static func commonsFile(_ name: String) -> URL? {
    var components = URLComponents(
      string: "https://commons.wikimedia.org/wiki/Special:FilePath/")!
    components.path += name
    components.queryItems = [URLQueryItem(name: "width", value: "600")]
    return components.url
  }
}
