import Foundation

/// How often a work has been published, from Open Library (free, no key): its edition count,
/// first year and languages. A work with several editions is a book people buy, whatever
/// Wikipedia says about it (Michael Lewis's "Boomerang" has one Wikipedia article and dozens of
/// editions). Two requests per author, plus one per Open Library author ID: Wikidata's work IDs
/// in one, the author's own works list in the other.
struct OpenLibraryCatalog: Sendable {
  struct Record: Equatable, Sendable {
    let editions: Int
    let firstYear: Int?
    /// Open Library's language codes ("eng", "ger").
    var languages: Set<String> = []
    /// Its cover on Open Library's cover service.
    var coverID: Int? = nil

    var coverURL: URL? {
      coverID.flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-M.jpg") }
    }
  }

  /// One of the author's works as Open Library lists it.
  struct Work: Equatable, Sendable {
    /// Open Library's work ID ("OL66554W").
    let id: String
    let title: String
    let record: Record
    /// Written by them first, not a book they contributed to.
    let isTheirs: Bool
  }

  let transport: any HTTPTransport

  /// Records for these work IDs ("OL66554W"), in one request per 40 IDs.
  func works(_ ids: [String]) async throws -> [String: Record] {
    let workIDs = Array(Set(ids.filter { $0.hasPrefix("OL") && $0.hasSuffix("W") })).sorted()
    var found: [String: Record] = [:]
    for start in stride(from: 0, to: workIDs.count, by: 40) {
      let batch = workIDs[start..<min(start + 40, workIDs.count)]
      let query = "key:(" + batch.map { "/works/\($0)" }.joined(separator: " OR ") + ")"
      for doc in try await search(["q": query, "limit": "100"]) {
        guard let id = doc.id else { continue }
        found[id] = doc.record
      }
    }
    return found
  }

  /// The author's works, most published first (at most 200). By their Open Library author IDs
  /// when Wikidata has them (a name is shared: there are several Michael Lewises), else by name.
  func authorWorks(keys: [String], name: String) async throws -> [Work] {
    let resolved = try await current(keys)
    if !resolved.isEmpty {
      let query = resolved.map { "author_key:\($0)" }.joined(separator: " OR ")
      return try await search(["q": query, "limit": "200", "sort": "editions"]).compactMap { doc in
        guard let title = doc.title, let id = doc.id else { return nil }
        let authors = doc.authorKey ?? []
        guard authors.contains(where: resolved.contains) else { return nil }
        return Work(
          id: id, title: title, record: doc.record,
          isTheirs: authors.first.map(resolved.contains) ?? false)
      }
    }
    let surname = TextMatch.surname(of: name) ?? ""
    func isThem(_ author: String) -> Bool { TextMatch.names(author, surname: surname) }
    return try await search(["author": name, "limit": "200", "sort": "editions"]).compactMap {
      doc in
      guard let title = doc.title, let id = doc.id, (doc.authorName ?? []).contains(where: isThem)
      else { return nil }
      return Work(
        id: id, title: title, record: doc.record,
        isTheirs: doc.authorName?.first.map(isThem) ?? false)
    }
  }

  /// The author's works by title key, keeping the most published record per key.
  static func byTitle(_ works: [Work]) -> [String: Record] {
    var found: [String: Record] = [:]
    for work in works {
      for key in TitleKey.variants(work.title)
      where (found[key]?.editions ?? -1) < work.record.editions {
        found[key] = work.record
      }
    }
    return found
  }

  /// Author IDs as they are now: merged authors redirect to the one kept.
  private func current(_ keys: [String]) async throws -> [String] {
    var resolved: [String] = []
    for key in keys where key.hasPrefix("OL") && key.hasSuffix("A") {
      let url = URL(string: "https://openlibrary.org/authors/\(key).json")!
      // Unreachable: thrown. A page it no longer has (an HTTP error, a stale key on Wikidata)
      // or an answer that isn't an author: the key as it is.
      let data: Data
      do {
        data = try await transport.data(from: url)
      } catch is HTTPError {
        resolved.append(key)
        continue
      }
      guard let author = try? JSONDecoder().decode(Author.self, from: data) else {
        resolved.append(key)
        continue
      }
      let target =
        author.type?.key == "/type/redirect"
        ? author.location?.split(separator: "/").last.map(String.init) : nil
      resolved.append(target ?? key)
    }
    return Array(Set(resolved)).sorted()
  }

  /// Throws when Open Library can't be reached or answers something else than results (an
  /// error page): never "no works".
  private func search(_ query: [String: String]) async throws -> [Doc] {
    var components = URLComponents(string: "https://openlibrary.org/search.json")!
    components.queryItems =
      query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
      + [
        URLQueryItem(
          name: "fields",
          value:
            "key,title,edition_count,first_publish_year,author_name,author_key,language,cover_i")
      ]
    let data = try await transport.data(from: components.url!)
    return try JSONDecoder().decode(Response.self, from: data).docs
  }

  private struct Doc: Decodable {
    let key: String?
    let title: String?
    let editionCount: Int?
    let firstPublishYear: Int?
    let authorName: [String]?
    let authorKey: [String]?
    let language: [String]?
    let coverI: Int?

    var id: String? { key?.split(separator: "/").last.map(String.init) }

    var record: Record {
      Record(
        editions: editionCount ?? 0, firstYear: firstPublishYear, languages: Set(language ?? []),
        coverID: coverI)
    }

    enum CodingKeys: String, CodingKey {
      case key, title, language
      case editionCount = "edition_count"
      case firstPublishYear = "first_publish_year"
      case authorName = "author_name"
      case authorKey = "author_key"
      case coverI = "cover_i"
    }
  }
  private struct Response: Decodable { let docs: [Doc] }
  private struct Author: Decodable {
    struct Kind: Decodable { let key: String }
    let type: Kind?
    let location: String?
  }
}
