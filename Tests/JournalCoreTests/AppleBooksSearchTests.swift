import Foundation
import Testing

@testable import JournalCore

/// Apple Books searches books beside Open Library: clean titles and the usual
/// author spelling, merged with Open Library's details when both find the same book.
@Suite struct AppleBooksSearchTests {
  private let openLibrary = Candidate(
    title: "Crime and Punishment", creator: "Fiódor Dostoievski", mediaType: .book, year: 1866,
    coverURL: URL(string: "https://covers.openlibrary.org/b/id/1-L.jpg"),
    sourceURL: URL(string: "https://openlibrary.org/works/OL166894W"),
    externalID: "openlibrary:/works/OL166894W", pageCount: 545, isFiction: true,
    popularity: 4984)

  private func apple(_ id: Int, by creator: String = "Fyodor Dostoyevsky") -> Candidate {
    Candidate(
      title: "Crime and Punishment", creator: creator, mediaType: .book, year: 2012,
      coverURL: URL(string: "https://is1-ssl.mzstatic.com/\(id)/600x600bb.jpg"),
      sourceURL: URL(string: "https://books.apple.com/us/book/id\(id)"),
      externalID: "applebooks:\(id)")
  }

  @Test func theSameBookFromBothShowsOnceWithTheBestOfEach() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([openLibrary])),
      FixedSource(result: .success([apple(1), apple(2)])),
    ])

    let books = await lookup.search("crime and punishment").candidates

    #expect(books.count == 1)
    let book = books[0]
    #expect(book.title == "Crime and Punishment")
    #expect(book.creator == "Fyodor Dostoyevsky")  // Apple's usual spelling
    // Open Library's cover and page first: Apple's artwork is only for when there's no other.
    #expect(book.coverURL?.host() == "covers.openlibrary.org")
    #expect(book.sourceURL?.host() == "openlibrary.org")  // the cover's page, for its credit
    #expect(book.pageCount == 545)  // Open Library's details
    #expect(book.isFiction == true)
    #expect(book.year == 1866)
    #expect(book.popularity == 4984)
  }

  @Test func appleCoverOnlyWhenOpenLibraryHasNone() async {
    let noCover = Candidate(
      title: "Crime and Punishment", creator: "Fiódor Dostoievski", mediaType: .book, year: 1866,
      coverURL: nil, sourceURL: URL(string: "https://openlibrary.org/works/OL166894W"),
      externalID: "openlibrary:/works/OL166894W", pageCount: 545)
    let lookup = Lookup(sources: [
      FixedSource(result: .success([noCover])), FixedSource(result: .success([apple(1)])),
    ])

    let book = await lookup.search("crime and punishment").candidates[0]

    #expect(book.coverURL?.host() == "is1-ssl.mzstatic.com")
    #expect(book.sourceURL?.host() == "books.apple.com")  // Apple's store page, for its credit
    #expect(book.pageCount == 545)
  }

  @Test func differentBooksWithTheSameTitleStayApart() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([openLibrary])),
      FixedSource(result: .success([apple(3, by: "Mark Kermode")])),
    ])

    let creators = await lookup.search("crime and punishment").candidates.map(\.creator)

    #expect(creators == ["Fiódor Dostoievski", "Mark Kermode"])
  }

  @Test func shortSurnamesMustMatchExactlyToCountAsTheSameAuthor() async {
    func book(_ creator: String, _ id: String) -> Candidate {
      Candidate(
        title: "Collected Poems", creator: creator, mediaType: .book, year: nil, coverURL: nil,
        sourceURL: nil, externalID: id)
    }
    let lookup = Lookup(sources: [
      FixedSource(result: .success([book("Li Bo", "openlibrary:/works/1")])),
      FixedSource(result: .success([book("Wang Bai", "applebooks:2")])),
    ])

    #expect(await lookup.search("collected poems").candidates.count == 2)
  }

  @Test func itSearchesTheUSStoreThenTheLocalOne() async throws {
    let empty = Data(#"{"resultCount":0,"results":[]}"#.utf8)
    let transport = RoutingTransport([
      ("country=US", empty), ("country=FR", try fixture("applebooks-seed-money")),
    ])
    let source = AppleBooksSource(transport: transport, country: "FR")

    let hits = try await source.search("seed money")

    #expect(hits.first?.title == "Seed Money")
    #expect(transport.requested.count == 2)
  }

  @Test func bookSearchAsksAppleBooksToo() {
    #expect(Lookup.sources.contains { $0 is AppleBooksSource })
  }
}
