import Foundation
import Testing

@testable import JournalCore

/// The search yardstick: real searches people make, each with the item they mean.
/// Scores how often that item is the first hit and how often it's among the hits shown, and
/// names every miss. Needs the network: runs only from `scripts/live-search.sh`. Never fails
/// on the score: it measures. Every change to search should hold or raise both numbers.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MULL_LIVE"] == "1"))
struct SearchBenchmark {
  struct Case: Sendable {
    let query: String
    let type: MediaType
    let title: String
    /// A name the hit's creator should contain ("Dostoevsky"), when the title alone is shared.
    var creator: String? = nil
    /// The exact title of something less famous than a near-match ("a game of thrones" is the
    /// book, not the series): guards against weighting fame too much.
    var exact = false
  }

  static let cases: [Case] = [
    // Books: classics (often listed under their original title), modern, namesakes.
    Case(
      query: "crime and punishment", type: .book, title: "Crime and Punishment",
      creator: "Dostoevsky"),
    Case(query: "schachnovelle zweig", type: .book, title: "Schachnovelle"),
    Case(query: "thinking fast and slow", type: .book, title: "Thinking, Fast and Slow"),
    Case(query: "sapiens", type: .book, title: "Sapiens", creator: "Harari"),
    Case(query: "atomic habits", type: .book, title: "Atomic Habits"),
    Case(query: "the great gatsby", type: .book, title: "The Great Gatsby", creator: "Fitzgerald"),
    Case(
      query: "pride and prejudice", type: .book, title: "Pride and Prejudice", creator: "Austen"),
    Case(query: "war and peace", type: .book, title: "War and Peace", creator: "Tolstoy"),
    Case(query: "the hobbit", type: .book, title: "The Hobbit", creator: "Tolkien"),
    Case(query: "project hail mary", type: .book, title: "Project Hail Mary"),
    Case(query: "mistborn", type: .book, title: "Mistborn", creator: "Sanderson"),
    Case(query: "dune frank herbert", type: .book, title: "Dune", creator: "Herbert"),
    // Films: famous ones sharing a title with obscure ones.
    Case(query: "a few good men", type: .film, title: "A Few Good Men"),
    Case(query: "12 angry men", type: .film, title: "12 Angry Men"),
    Case(query: "dune part two", type: .film, title: "Dune: Part Two"),
    Case(query: "inception", type: .film, title: "Inception"),
    Case(query: "the godfather", type: .film, title: "The Godfather"),
    Case(query: "oppenheimer", type: .film, title: "Oppenheimer"),
    Case(query: "interstellar", type: .film, title: "Interstellar"),
    Case(query: "the shawshank redemption", type: .film, title: "The Shawshank Redemption"),
    Case(query: "parasite", type: .film, title: "Parasite", creator: "Bong"),
    Case(query: "pulp fiction", type: .film, title: "Pulp Fiction"),
    // Series.
    Case(query: "breaking bad", type: .series, title: "Breaking Bad"),
    Case(query: "doctor who", type: .series, title: "Doctor Who"),
    Case(query: "shadow & bone", type: .series, title: "Shadow and Bone"),
    Case(query: "severance", type: .series, title: "Severance"),
    Case(query: "succession", type: .series, title: "Succession"),
    Case(query: "the bear", type: .series, title: "The Bear"),
    Case(query: "game of thrones", type: .series, title: "Game of Thrones"),
    Case(query: "true detective", type: .series, title: "True Detective"),
    // Podcasts: shows and episodes.
    Case(
      query: "methods of rationality", type: .podcastEpisode,
      title: "Harry Potter and The Methods of Rationality Audiobook"),
    Case(query: "acquired tesla", type: .podcastEpisode, title: "Tesla"),
    Case(query: "huberman lab", type: .podcastEpisode, title: "Huberman Lab"),
    Case(query: "hardcore history", type: .podcastEpisode, title: "Dan Carlin's Hardcore History"),
    Case(query: "serial podcast", type: .podcastEpisode, title: "Serial"),
    Case(query: "lex fridman podcast", type: .podcastEpisode, title: "Lex Fridman Podcast"),
    // Typos: one slip in a longer word.
    Case(
      query: "crime and punishement", type: .book, title: "Crime and Punishment",
      creator: "Dostoevsky"),
    Case(query: "the shawshank redemtion", type: .film, title: "The Shawshank Redemption"),
    Case(query: "breakng bad", type: .series, title: "Breaking Bad"),
    Case(query: "atomic habbits", type: .book, title: "Atomic Habits"),
    Case(query: "intersteller", type: .film, title: "Interstellar"),
    Case(
      query: "sunrise on the reaping", type: .film,
      title: "The Hunger Games: Sunrise on the Reaping"),
    // Exact titles of less famous things than a near-match.
    Case(
      query: "a game of thrones", type: .book, title: "A Game of Thrones", creator: "Martin",
      exact: true),
    Case(
      query: "dune messiah", type: .book, title: "Dune Messiah", creator: "Herbert", exact: true),
    Case(
      query: "the martian chronicles", type: .book, title: "The Martian Chronicles",
      creator: "Bradbury", exact: true),
    Case(
      query: "harry potter and the cursed child", type: .book,
      title: "Harry Potter and the Cursed Child", exact: true),
    Case(query: "the lost metal", type: .book, title: "The Lost Metal", exact: true),
    Case(query: "the alloy of law", type: .book, title: "The Alloy of Law", exact: true),
    Case(
      query: "the godfather part ii", type: .film, title: "The Godfather Part II", exact: true),
    Case(query: "toy story 4", type: .film, title: "Toy Story 4", exact: true),
    Case(query: "detectorists", type: .series, title: "Detectorists", exact: true),
    Case(query: "darknet diaries", type: .podcastEpisode, title: "Darknet Diaries", exact: true),
    Case(
      query: "freakonomics radio", type: .podcastEpisode, title: "Freakonomics Radio", exact: true),
    // Typed in French or German, found under another name: the minimum match must not drop them.
    Case(query: "le parrain", type: .film, title: "The Godfather"),
    Case(query: "der pate", type: .film, title: "The Godfather"),
    Case(query: "le fabuleux destin d'amélie poulain", type: .film, title: "Amélie"),
    Case(query: "krieg und frieden", type: .book, title: "Krieg und Frieden"),
    Case(query: "le petit prince", type: .book, title: "Le Petit Prince"),
    Case(query: "der kleine prinz", type: .book, title: "Der kleine Prinz"),
    Case(query: "el laberinto del fauno", type: .film, title: "Pan's Labyrinth"),
    Case(query: "la vita è bella", type: .film, title: "Life Is Beautiful"),
    Case(query: "the godfahter", type: .film, title: "The Godfather"),
    Case(query: "the office uk series", type: .series, title: "The Office"),
  ]

  /// Searches that mean nothing in particular: what they show used to be junk.
  static let junk = [
    "qwxz plorb", "asdfgh", "purple elephant dancing", "lorem ipsum dolor", "blorptastic",
    "my favourite thing", "zxcvbnm", "random words here", "xkcd zebra", "flibbertigibbet",
  ]

  /// Keeps every source's raw answer, before the minimum match drops anything.
  actor Answers {
    var hits: [Candidate] = []
    func add(_ found: [Candidate]) { hits += found }
    func take() -> [Candidate] {
      defer { hits = [] }
      return hits
    }
  }

  struct Recording: MetadataSource {
    let source: any MetadataSource
    let answers: Answers
    var media: Set<MediaType> { source.media }
    func search(_ text: String) async throws -> [Candidate] {
      let found = try await source.search(text)
      await answers.add(found)
      return found
    }
  }

  /// Per group: how often first, how often shown, and the average place (not shown counts as
  /// one past the last shown).
  private struct Tally {
    var first = 0
    var shown = 0
    var places = 0
    var total = 0

    mutating func add(_ position: Int?) {
      total += 1
      if position == 0 { first += 1 }
      if position != nil { shown += 1 }
      places += (position ?? Lookup.visibleHits) + 1
    }

    func line(_ name: String) -> String {
      let average = total == 0 ? 0 : Double(places) / Double(total)
      return "BENCH \(name) first hit: \(first)/\(total) · among \(Lookup.visibleHits): "
        + "\(shown)/\(total) · average place \(String(format: "%.2f", average))"
    }
  }

  /// Seconds between searches.
  static let pause = 4.0

  @Test func score() async {
    let answers = Answers()
    let lookup = Lookup(
      sources: Lookup.sources.map { Recording(source: $0, answers: answers) })
    var famous = Tally()
    var exact = Tally()
    // A search where a source didn't answer measures the network, not the ranking.
    var failed: [String] = []
    // The meant item found by a source but dropped by the minimum match: must stay 0.
    var wronglyDropped: [String] = []
    for meant in Self.cases {
      // Apple refuses a client that searches in bursts (403), which would score the last
      // searches as misses: one search every few seconds, as a person types.
      try? await Task.sleep(for: .seconds(Self.pause))
      let result = await lookup.search(meant.query)
      if result.someSourcesFailed { failed.append(meant.query) }
      let raw = await answers.take()
      Self.reportDropped(raw, meant.query)
      if raw.contains(where: { Self.isMeant($0, meant) && !Lookup.matchesEnough($0, meant.query) })
      {
        wronglyDropped.append(meant.query)
      }
      let hits = Array(result.candidates.prefix(Lookup.visibleHits))
      let position = hits.firstIndex { Self.isMeant($0, meant) }
      if meant.exact { exact.add(position) } else { famous.add(position) }
      if position != 0 {
        let got = hits.prefix(3).map {
          "\($0.mediaType.rawValue) \($0.title) (\($0.creator ?? "-"))"
        }
        let place = position.map { "#\($0 + 1)" } ?? "not shown"
        print("BENCH miss | \(meant.query) | \(place) | top: \(got.joined(separator: " · "))")
      }
    }
    var junkShown = 0
    for query in Self.junk {
      try? await Task.sleep(for: .seconds(Self.pause))
      let shown = await lookup.search(query).candidates.count
      junkShown += shown
      let raw = await answers.take()
      Self.reportDropped(raw, query)
      print("BENCH junk | \(query) | \(shown) shown of \(raw.count) found")
    }
    print("BENCH sources failed in \(failed.count) searches: \(failed.joined(separator: ", "))")
    print(
      "BENCH right hits dropped: \(wronglyDropped.count) \(wronglyDropped.joined(separator: ", "))")
    print("BENCH junk shown: \(junkShown) in \(Self.junk.count) searches")
    print(famous.line("famous"))
    print(exact.line("exact"))
  }

  /// What the minimum match dropped, to read by eye: none of it should be what was meant.
  static func reportDropped(_ raw: [Candidate], _ query: String) {
    let dropped = raw.filter { !Lookup.matchesEnough($0, query) }
    guard !dropped.isEmpty else { return }
    let titles = dropped.map { "\($0.mediaType.rawValue) \($0.title) (\($0.creator ?? "-"))" }
    print(
      "BENCH dropped | \(query) | \(dropped.count) of \(raw.count) | "
        + titles.joined(separator: " · "))
  }

  /// The meant item: same medium, same title (ignoring case, accents, punctuation, "&"), and
  /// the creator's name when one is given.
  static func isMeant(_ hit: Candidate, _ meant: Case) -> Bool {
    guard hit.mediaType == meant.type, simple(hit.title) == simple(meant.title) else {
      return false
    }
    guard let creator = meant.creator else { return true }
    // Spellings of a name vary ("Dostoevsky", "Dostoyevsky"): two letters of slack.
    let surname = simple(creator)
    return simple(hit.creator ?? "").split(separator: " ").contains {
      TextMatch.editDistance(String($0), surname) <= 2
    }
  }

  static func simple(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
      .replacingOccurrences(of: "&", with: " and ")
      .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
  }
}
