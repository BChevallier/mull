import Foundation
import Testing

@testable import JournalCore

@Suite struct OpenLibrarySourceTests {
  @Test func schachnovelleByZweigIsTheFirstHit() async throws {
    let source = OpenLibrarySource(
      transport: FakeTransport(try fixture("openlibrary-schachnovelle-zweig")))

    let first = try #require(try await source.search("Schachnovelle Zweig").first)

    #expect(first.title == "Schachnovelle")
    #expect(first.creator == "Stefan Zweig")
    #expect(first.mediaType == .book)
    #expect(first.year == 1943)
    #expect(first.coverURL == URL(string: "https://covers.openlibrary.org/b/id/5548285-L.jpg"))
    #expect(first.externalID == "openlibrary:/works/OL28429W")
  }

  @Test func theSameBookBySameAuthorAppearsOnce() async throws {
    let source = OpenLibrarySource(
      transport: FakeTransport(try fixture("openlibrary-schachnovelle-zweig")))

    let hits = try await source.search("Schachnovelle Zweig")

    let zweigSchachnovelles = hits.filter {
      $0.title == "Schachnovelle" && $0.creator == "Stefan Zweig"
    }
    #expect(zweigSchachnovelles.count == 1)
  }

  @Test func aBookWithoutCoverOrAuthorStillShowsUp() async throws {
    let json = #"{"docs":[{"key":"/works/OL1W","title":"Untitled Notes"}]}"#
    let source = OpenLibrarySource(transport: FakeTransport(Data(json.utf8)))

    let hit = try #require(try await source.search("notes").first)

    #expect(hit.title == "Untitled Notes")
    #expect(hit.creator == nil)
    #expect(hit.coverURL == nil)
  }

  @Test func theQueryIsSentEncoded() async throws {
    let transport = FakeTransport(Data(#"{"docs":[]}"#.utf8))
    let source = OpenLibrarySource(transport: transport)

    _ = try await source.search("Der Prozeß Kafka")

    let url = try #require(transport.requested.first)
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    #expect(url.host() == "openlibrary.org")
    #expect(query?.first { $0.name == "q" }?.value == "Der Prozeß Kafka")
  }
}

@Suite struct LookupTests {
  @Test func aFailingSourceMeansNoHitsButNoCrash() async {
    let lookup = Lookup(sources: [OpenLibrarySource(transport: FakeTransport(failing: Offline()))])

    let result = await lookup.search("Schachnovelle")

    #expect(result.candidates.isEmpty)
    #expect(result.someSourcesFailed)
  }

  @Test(arguments: ["", " ", "a"])
  func tooShortQueriesAreNotSent(text: String) async {
    let transport = FakeTransport(Data(#"{"docs":[]}"#.utf8))
    let lookup = Lookup(sources: [OpenLibrarySource(transport: transport)])

    let result = await lookup.search(text)

    #expect(result.candidates.isEmpty)
    #expect(transport.requested.isEmpty)
  }
}

@MainActor
@Suite struct LogCandidateTests {
  @Test func loggingAHitKeepsItsDetails() throws {
    let journal = try makeJournal()
    let candidate = Candidate(
      title: "Schachnovelle", creator: "Stefan Zweig", mediaType: .book, year: 1943,
      coverURL: URL(string: "https://covers.openlibrary.org/b/id/5548285-L.jpg"),
      sourceURL: URL(string: "https://openlibrary.org/works/OL28429W"),
      externalID: "openlibrary:/works/OL28429W")

    let item = try journal.logItem(candidate)

    #expect(item.title == "Schachnovelle")
    #expect(item.creator == "Stefan Zweig")
    #expect(item.mediaType == .book)
    #expect(item.coverURL == candidate.coverURL)
    #expect(try journal.savedReflection(for: item.id).fields.count == 4)
  }
}

@Suite struct DefaultPickTests {
  private func book(_ title: String) -> Candidate {
    Candidate(
      title: title, creator: nil, mediaType: .book, year: nil, coverURL: nil, sourceURL: nil,
      externalID: nil)
  }

  @Test func theTopHitIsPreselectedWhenTheQueryNamesIt() {
    let pick = Lookup.defaultPick(
      query: "schachnovelle zweig", candidates: [book("Schachnovelle"), book("Stefan Zweig")])
    #expect(pick == 0)
  }

  @Test func typedTextWinsWhenTheTopHitIsOnlyALooseMatch() {
    let pick = Lookup.defaultPick(
      query: "Lecture 4", candidates: [book("Lecture 4 on the Philosophy of Mind")])
    #expect(pick == nil)
  }

  @Test func matchingIgnoresCaseAndAccents() {
    // Case folding treats ß as ss, so German titles typed without ß still match.
    #expect(Lookup.defaultPick(query: "der prozess kafka", candidates: [book("Der Prozeß")]) == 0)
    #expect(Lookup.defaultPick(query: "CAFÉ society", candidates: [book("Cafe Society")]) == 0)
  }

  @Test func noCandidatesMeansNoPick() {
    #expect(Lookup.defaultPick(query: "anything", candidates: []) == nil)
  }
}

/// A work listed under its original title ("Преступление и наказание") shows the title of the
/// edition that matches what was typed, so a translated classic is found by its usual name.
@Suite struct OpenLibraryEditionTitleTests {
  private func search(_ query: String, workTitle: String, editionTitle: String?) async throws
    -> String?
  {
    let edition = editionTitle.map { #","editions":{"docs":[{"title":"\#($0)"}]}"# } ?? ""
    let json =
      #"{"docs":[{"key":"/works/OL1W","title":"\#(workTitle)","author_name":["Fyodor Dostoevsky"]\#(edition)}]}"#
    let source = OpenLibrarySource(transport: FakeTransport(Data(json.utf8)))
    return try await source.search(query).first?.title
  }

  @Test func theMatchingEditionsTitleIsShown() async throws {
    let title = try await search(
      "crime and punishment", workTitle: "Преступление и наказание",
      editionTitle: "Crime and Punishment")
    #expect(title == "Crime and Punishment")
  }

  @Test func theWorksTitleStaysWhenItMatchesAsWell() async throws {
    let title = try await search(
      "schachnovelle", workTitle: "Schachnovelle", editionTitle: "The Royal Game")
    #expect(title == "Schachnovelle")
  }
}
