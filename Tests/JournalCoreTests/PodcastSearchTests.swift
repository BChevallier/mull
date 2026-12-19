import Foundation
import Testing

@testable import JournalCore

@Suite struct ITunesPodcastSourceTests {
  @Test func acquiredTeslaIsTheFirstHit() async throws {
    let source = ITunesPodcastSource(transport: FakeTransport(try fixture("itunes-acquired-tesla")))

    let first = try #require(try await source.search("Acquired Tesla").first)

    #expect(first.title == "Tesla")
    #expect(first.creator == "Acquired")
    #expect(first.mediaType == .podcastEpisode)
    #expect(first.year == 2018)
    #expect(first.coverURL?.absoluteString.hasSuffix("600x600bb.jpg") == true)
    #expect(first.externalID?.hasPrefix("itunes:") == true)
    #expect(first.sourceURL?.host() == "podcasts.apple.com")
  }

  @Test func theRequestsAskForShowsAndForEpisodes() async throws {
    let transport = FakeTransport(Data(#"{"results":[]}"#.utf8))
    let source = ITunesPodcastSource(transport: transport, country: "DE")

    _ = try await source.search("Acquired Tesla")

    let queries = transport.requested.map { url in
      Dictionary(
        uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
          ?? []).map { ($0.name, $0.value ?? "") })
    }
    #expect(transport.requested.allSatisfy { $0.host() == "itunes.apple.com" })
    #expect(Set(queries.map { $0["entity"] }) == ["podcast", "podcastEpisode"])
    #expect(queries.allSatisfy { $0["term"] == "Acquired Tesla" && $0["country"] == "DE" })
  }
}

private func hit(_ title: String, _ type: MediaType, by creator: String? = nil) -> Candidate {
  Candidate(
    title: title, creator: creator, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
    externalID: "\(type.rawValue):\(title)")
}

@Suite struct InterleavingTests {
  @Test func resultsAlternateByRankAcrossSources() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("B1", .book, by: "Lynch"), hit("B2", .book, by: "Lynch"),
          hit("B3", .book, by: "Lynch"),
        ])),
      FixedSource(result: .success([hit("F1", .film, by: "Lynch")])),
    ])

    let titles = await lookup.search("lynch").candidates.map(\.title)

    // Two of each medium at most in "All": B3 waits for the Books chip.
    #expect(titles == ["B1", "F1", "B2"])
  }

  @Test func oneFailingSourceDoesNotHideTheOthers() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .failure(Offline())),
      FixedSource(result: .success([hit("P1", .podcastEpisode)])),
    ])

    let result = await lookup.search("p1")

    #expect(result.candidates.map(\.title) == ["P1"])
    #expect(result.someSourcesFailed)
  }
}

@Suite struct DefaultPickAcrossSourcesTests {
  @Test func aHitWhoseCreatorWasAlsoTypedWins() {
    let candidates = [
      hit("Tesla", .book, by: "W. Bernard Carlson"), hit("Tesla", .podcastEpisode, by: "Acquired"),
    ]

    #expect(Lookup.defaultPick(query: "Acquired Tesla", candidates: candidates) == 1)
  }

  @Test func aTitleOnlyMatchOnTheTopHitStillCounts() {
    let candidates = [hit("Schachnovelle", .book), hit("Chess", .podcastEpisode, by: "Radiolab")]

    #expect(Lookup.defaultPick(query: "schachnovelle", candidates: candidates) == 0)
  }
}

/// Results closest to what was typed come first, whichever source found them; taking turns
/// between sources only breaks ties.
@Suite struct MatchOrderTests {
  private func lookup(_ lists: [[Candidate]]) -> Lookup {
    Lookup(sources: lists.map { FixedSource(result: .success($0)) })
  }

  @Test func anExactTitleBeatsALooseMatchFromAnEarlierSource() async {
    let result = await lookup([
      [hit("Atomic Habits: Build Good Habits & Break Bad Ones", .book)],
      [hit("Breaking Bad News", .podcastEpisode)],
      [],
      [
        hit("Breaking Bad", .series), hit("Breaking Bad: Original Minisodes", .series),
        hit("Talking Bad", .series),
      ],
    ]).search("breaking bad")

    #expect(
      result.candidates.map(\.title) == [
        // Two series at most: the closest.
        "Breaking Bad", "Breaking Bad: Original Minisodes", "Breaking Bad News",
        "Atomic Habits: Build Good Habits & Break Bad Ones",
      ])
  }

  @Test func titlesWithAllTheWordsComeBeforeTheRest() async {
    let result = await lookup([
      [hit("The Tale of a Doctor", .book), hit("Who Is the Doctor?", .book)],
      [hit("Doctor Who", .series)],
    ]).search("doctor who")

    #expect(
      result.candidates.map(\.title) == [
        "Doctor Who", "Who Is the Doctor?", "The Tale of a Doctor",
      ])
  }

  @Test func caseAndAccentsDoNotMatter() async {
    let result = await lookup([
      [hit("Something Else", .book)], [hit("AMÉLIE", .film)],
    ]).search("amelie")

    #expect(result.candidates.first?.title == "AMÉLIE")
  }
}

/// "&" and "and" are the same word when matching titles ("shadow & bone" → "Shadow and Bone").
@Suite struct AmpersandMatchTests {
  @Test func anAmpersandMatchesAnd() async {
    let lookup = Lookup(sources: [
      FixedSource(result: .success([hit("Shadow & Bone CH 1-4: Volcras", .podcastEpisode)])),
      FixedSource(result: .success([hit("Shadow and Bone", .series)])),
    ])

    let titles = await lookup.search("shadow & bone").candidates.map(\.title)

    #expect(titles == ["Shadow and Bone", "Shadow & Bone CH 1-4: Volcras"])
  }

  @Test func returnPicksTheTitleWhicheverWayAndIsWritten() {
    #expect(
      Lookup.defaultPick(query: "shadow & bone", candidates: [hit("Shadow and Bone", .series)]) == 0
    )
    #expect(
      Lookup.defaultPick(query: "shadow and bone", candidates: [hit("Shadow & Bone", .series)]) == 0
    )
  }
}
