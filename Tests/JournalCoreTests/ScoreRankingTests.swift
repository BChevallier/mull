import Foundation
import Testing

@testable import JournalCore

/// The search ranks by one score: how well the title matches, plus how well known it
/// is, minus a little for a podcast episode. Fame decides between equally good matches; it
/// doesn't beat a clearly better one.
@Suite struct ScoreRankingTests {
  private func hit(
    _ title: String, _ type: MediaType, by creator: String? = "Someone", fame: Double,
    show: Bool = false
  ) -> Candidate {
    let source =
      switch type {
      case .book: "openlibrary"
      case .film: "wikidata"
      case .series: "tvmaze"
      default: show ? "itunes-show" : "itunes"
      }
    // Popularity that Fame turns into about `fame`.
    let popularity: Double? =
      switch type {
      case .book: pow(5001, fame) - 1
      case .film: pow(101, fame) - 1
      case .series: fame * 100
      default: nil
      }
    return Candidate(
      title: title, creator: creator, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "\(source):\(title)-\(type.rawValue)", isPodcastShow: show,
      popularity: popularity)
  }

  private func ranked(_ query: String, _ hits: [Candidate]) async -> [String] {
    await Lookup(sources: hits.map { FixedSource(result: .success([$0])) })
      .search(query).candidates.map { "\($0.mediaType.rawValue) \($0.title)" }
  }

  @Test func theFamousOneLeadsAmongExactMatches() async {
    let order = await ranked(
      "inception", [hit("Inception", .book, fame: 0.35), hit("Inception", .film, fame: 0.95)])

    #expect(order == ["film Inception", "book Inception"])
  }

  @Test func theBookLeadsItsLessKnownSeries() async {
    let order = await ranked(
      "crime and punishment",
      [
        hit("Crime and Punishment", .series, fame: 0.6),
        hit("Crime and Punishment", .book, by: "Fyodor Dostoevsky", fame: 1),
      ])

    #expect(order.first == "book Crime and Punishment")
  }

  @Test func fameDoesntBeatAnExactTitle() async {
    let order = await ranked(
      "a game of thrones",
      [hit("Game of Thrones", .series, fame: 1), hit("A Game of Thrones", .book, fame: 0.2)])

    #expect(order.first == "book A Game of Thrones")
  }

  /// "Sunrise on the Reaping" is the film's own title after its series name.
  @Test func theTitleAfterASeriesNameIsExact() async {
    let order = await ranked(
      "sunrise on the reaping",
      [
        hit("Sunrise on the Reaping", .book, fame: 0.6),
        hit("The Hunger Games: Sunrise on the Reaping", .film, fame: 0.95),
      ])

    #expect(order.first == "film The Hunger Games: Sunrise on the Reaping")
  }

  /// "Dan Carlin's Hardcore History" is what people call "Hardcore History".
  @Test func aHostsNameBeforeTheTitleIsExact() {
    let show = hit("Dan Carlin's Hardcore History", .podcastEpisode, fame: 0.5, show: true)

    #expect(Lookup.closeness(show, "hardcore history") == 0)
    #expect(Lookup.closeness(show, "history") != 0)
  }

  /// Podcast episodes give way to books and films as close; a show named so doesn't.
  @Test func episodesSinkButAShowNamedSoDoesnt() async {
    let episodes = await ranked(
      "sapiens", [hit("Sapiens", .podcastEpisode, fame: 0.5), hit("Sapiens", .book, fame: 0.3)])
    let show = await ranked(
      "hardcore history",
      [
        hit("Hardcore History", .book, fame: 0.3),
        hit("Hardcore History", .podcastEpisode, fame: 0.5, show: true),
      ])

    #expect(episodes.first == "book Sapiens")
    #expect(show.first == "podcastEpisode Hardcore History")
  }
}

/// What the title rules that count as exact must not do.
@Suite struct ScoreRuleLimitsTests {
  private func hit(
    _ title: String, _ type: MediaType, by creator: String = "Someone", show: Bool = false
  ) -> Candidate {
    Candidate(
      title: title, creator: creator, mediaType: type, year: nil, coverURL: nil, sourceURL: nil,
      externalID: "\(show ? "itunes-show" : "x"):\(title)", isPodcastShow: show)
  }

  /// "Tale" isn't "The Handmaid's Tale": a host's name in front is a podcast show's rule only.
  @Test func aPossessiveTitleIsntExactForItsLastWord() {
    #expect(Lookup.closeness(hit("The Handmaid's Tale", .book), "tale") != 0)
    #expect(Lookup.closeness(hit("Ender's Game", .book), "game") != 0)
    #expect(
      Lookup.closeness(
        hit("Dan Carlin's Hardcore History", .podcastEpisode, show: true), "hardcore history")
        == 0)
  }

  /// "A Memoir" after a colon is a subtitle, not a title of its own.
  @Test func aShortSubtitleIsntATitle() {
    #expect(Lookup.closeness(hit("Educated: A Memoir", .book), "a memoir") != 0)
    #expect(Lookup.closeness(hit("Dune: Part Two", .film), "part two") != 0)
  }

  /// An episode named "Ep. 45: …" still gives way to a book of that title.
  @Test func anEpisodeWithANumberInFrontStillGivesWay() async {
    let episode = hit("Ep. 45: Sunrise on the Reaping", .podcastEpisode, by: "Book Talk")
    let book = hit("Sunrise on the Reaping", .book)

    #expect(
      Lookup.score(episode, "sunrise on the reaping") < Lookup.score(book, "sunrise on the reaping")
    )
  }

  /// Typing the show with the episode ("acquired tesla") lifts the episode's penalty.
  @Test func typingTheShowLiftsTheEpisodesPenalty() {
    let episode = hit("Tesla", .podcastEpisode, by: "Acquired")

    #expect(Lookup.score(episode, "acquired tesla") > Lookup.score(episode, "tesla"))
  }

  /// Return still logs the top hit only when the text names it: a host's or series' name in
  /// front leaves the pick to "Add".
  @Test func returnsSafetyHoldsOnTheNewOrder() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([hit("Dan Carlin's Hardcore History", .podcastEpisode, show: true)]))
    ])
    let hits = await lookup.search("hardcore history").candidates

    #expect(hits.first?.title == "Dan Carlin's Hardcore History")
    #expect(Lookup.defaultPick(query: "hardcore history", candidates: hits) == nil)
  }
}
