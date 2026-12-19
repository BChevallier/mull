import Foundation

/// Books from Open Library (openlibrary.org): free, no API key.
public struct OpenLibrarySource: MetadataSource {
  public var media: Set<MediaType> { [.book] }
  private let transport: any HTTPTransport
  private let limit: Int

  public init(transport: any HTTPTransport = URLSessionTransport(), limit: Int = 8) {
    self.transport = transport
    self.limit = limit
  }

  public func search(_ text: String) async throws -> [Candidate] {
    var components = URLComponents(string: "https://openlibrary.org/search.json")!
    components.queryItems = [
      URLQueryItem(name: "q", value: text),
      URLQueryItem(name: "limit", value: String(limit)),
      URLQueryItem(
        name: "fields",
        value:
          "key,title,author_name,first_publish_year,cover_i,number_of_pages_median,subject,"
          + "editions,editions.title,edition_count,readinglog_count"),
    ]
    let data = try await transport.data(from: components.url!)
    let response = try JSONDecoder().decode(Response.self, from: data)

    // Open Library often lists several editions of the same work; keep the first of each.
    var seen = Set<String>()
    return response.docs.compactMap { doc -> Candidate? in
      guard let title = Self.title(of: doc, for: text) else { return nil }
      let creator = doc.author_name?.first
      let key = "\(title.lowercased())|\(creator?.lowercased() ?? "")"
      guard seen.insert(key).inserted else { return nil }
      return Candidate(
        title: title,
        creator: creator,
        mediaType: .book,
        year: doc.first_publish_year,
        coverURL: doc.cover_i.flatMap {
          URL(string: "https://covers.openlibrary.org/b/id/\($0)-L.jpg")
        },
        sourceURL: doc.key.flatMap { URL(string: "https://openlibrary.org\($0)") },
        externalID: doc.key.map { SourceID.openLibrary.id($0) },
        pageCount: doc.number_of_pages_median,
        isFiction: Self.isFiction(subjects: doc.subject ?? []),
        popularity: Self.popularity(of: doc))
    }
  }

  /// The work's title, or the title of its edition that matches the query when the work's
  /// doesn't (a classic listed under its original title: "Преступление и наказание", found by
  /// "crime and punishment"). Open Library returns that edition first.
  private static func title(of doc: Response.Doc, for query: String) -> String? {
    let work = doc.title?.trimmingCharacters(in: .whitespaces) ?? ""
    let edition = doc.editions?.docs.first?.title?.trimmingCharacters(in: .whitespaces) ?? ""
    if !edition.isEmpty,
      work.isEmpty
        || Lookup.matchRank(edition, query) < Lookup.matchRank(work, query)
    {
      return edition
    }
    return work.isEmpty ? nil : work
  }

  /// Readers who shelved it plus its editions: the novel (thousands) over a study guide.
  private static func popularity(of doc: Response.Doc) -> Double? {
    guard doc.readinglog_count != nil || doc.edition_count != nil else { return nil }
    return Double((doc.readinglog_count ?? 0) + (doc.edition_count ?? 0))
  }

  // swift-format-ignore: AlwaysUseLowerCamelCase
  private struct Response: Decodable {
    struct Editions: Decodable {
      struct Edition: Decodable { let title: String? }
      let docs: [Edition]
    }
    struct Doc: Decodable {
      let key: String?
      let title: String?
      let editions: Editions?
      let edition_count: Int?
      let readinglog_count: Int?
      let author_name: [String]?
      let first_publish_year: Int?
      let cover_i: Int?
      let number_of_pages_median: Int?
      let subject: [String]?
    }
    let docs: [Doc]
  }
}

extension OpenLibrarySource {
  /// Fiction from Open Library's subjects: a "fiction" subject (but not "non-fiction") means
  /// fiction; "non-fiction" or "biography" means non-fiction; a long subject list without any
  /// fiction subject is non-fiction too (e.g. Thinking, Fast and Slow); otherwise unknown.
  static func isFiction(subjects: [String]) -> Bool? {
    let lowered = subjects.map { $0.lowercased() }
    let nonFiction = lowered.contains { $0.contains("nonfiction") || $0.contains("non-fiction") }
    let fiction = lowered.contains { subject in
      subject.replacingOccurrences(of: "nonfiction", with: "")
        .replacingOccurrences(of: "non-fiction", with: "").contains("fiction")
    }
    if fiction && !nonFiction { return true }
    if nonFiction || lowered.contains(where: { $0.contains("biography") }) { return false }
    if !fiction && subjects.count >= 10 { return false }
    return nil
  }
}
