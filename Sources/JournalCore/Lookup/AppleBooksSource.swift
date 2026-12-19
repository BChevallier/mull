import Foundation

/// Apple Books (the iTunes Search API, no key): searches books beside Open Library, with clean
/// titles and the usual author spelling, in popularity order; also the cover fallback when
/// Open Library has none. The US store first, the local one when it has nothing.
public struct AppleBooksSource: MetadataSource {
  public var media: Set<MediaType> { [.book] }
  private let transport: any HTTPTransport
  private let limit: Int
  private let country: String

  public init(
    transport: any HTTPTransport = URLSessionTransport(), limit: Int = 5,
    country: String = Locale.current.region?.identifier ?? "US"
  ) {
    self.transport = transport
    self.limit = limit
    self.country = country
  }

  public func search(_ text: String) async throws -> [Candidate] {
    // The US store first: titles are typed in English and its author names are the usual
    // English ones ("Dostoyevsky", not the German store's "Dostojewski"). The local store
    // finds what the US one doesn't carry.
    var books = try await search(text, in: "US")
    if books.isEmpty, country != "US" { books = try await search(text, in: country) }
    // The store lists each edition: one hit per title and author is enough.
    var seen = Set<String>()
    return books.filter { seen.insert("\($0.title.lowercased())|\($0.creator ?? "")").inserted }
  }

  private func search(_ text: String, in store: String) async throws -> [Candidate] {
    var components = URLComponents(string: "https://itunes.apple.com/search")!
    components.queryItems = [
      URLQueryItem(name: "term", value: text),
      URLQueryItem(name: "media", value: "ebook"),
      URLQueryItem(name: "limit", value: String(limit)),
      URLQueryItem(name: "country", value: store),
    ]
    let response = try JSONDecoder().decode(
      Response.self, from: try await transport.data(from: components.url!))
    return response.results.compactMap { book in
      guard let title = book.trackName else { return nil }
      return Candidate(
        title: title, creator: book.artistName, mediaType: .book,
        year: book.releaseDate.flatMap { Int($0.prefix(4)) },
        // The search returns 100 px artwork; the same image exists at 600 px.
        coverURL: book.artworkUrl100.flatMap {
          URL(string: $0.replacingOccurrences(of: "100x100bb", with: "600x600bb"))
        },
        sourceURL: book.trackViewUrl.flatMap(URL.init(string:)),
        externalID: book.trackId.map { SourceID.appleBooks.id($0) },
        popularity: book.userRatingCount.map(Double.init))
    }
  }

  private struct Response: Decodable {
    struct Book: Decodable {
      let trackId: Int?
      let trackName: String?
      let artistName: String?
      let userRatingCount: Int?
      let artworkUrl100: String?
      let trackViewUrl: String?
      let releaseDate: String?
    }
    let results: [Book]
  }
}
