import Foundation

public struct LookupResult: Equatable, Sendable {
  public var candidates: [Candidate]
  /// True when at least one source couldn't answer (e.g. offline). The UI still offers
  /// "Add '<text>'", so logging never depends on the network.
  public var someSourcesFailed: Bool
  /// The text was a link: `candidates` holds the one item it resolved to.
  public var isLink: Bool = false
  /// Every source has answered (or failed). Until then more hits may still come in.
  public var isComplete: Bool = true

  public static let empty = LookupResult(candidates: [], someSourcesFailed: false)
}

/// Asks every source at once. Hits closest to what was typed come first (`matchRank`); among
/// equally close ones, sources take turns: each one's best hit, then each one's second-best.
/// A failing source never hides the others.
public struct Lookup: Sendable {
  public static let minimumQueryLength = 2
  /// How many hits the search box shows; a hit ranked below this is as good as not found.
  public static let visibleHits = 8
  private let sources: [any MetadataSource]
  private let links: LinkResolver

  public init(sources: [any MetadataSource], links: LinkResolver = LinkResolver()) {
    self.sources = sources
    self.links = links
  }

  /// The sources the app and Shortcuts search: books, podcasts, films and series. YouTube
  /// videos come only from a pasted or shared link (`LinkResolver`), never from search.
  public static var sources: [any MetadataSource] {
    [
      OpenLibrarySource(), AppleBooksSource(), ITunesPodcastSource(), WikidataFilmSource(),
      TVmazeSeriesSource(),
    ]
  }

  /// The app's search, as Shortcuts uses it.
  public static let live = Lookup(sources: sources)

  /// Searches typed text; a pasted link skips search and resolves to exactly one item.
  /// With a medium, only the sources that find it are asked and only its hits come back
  /// (a link still resolves to whatever it is). Waits for every source.
  public func search(_ text: String, medium: MediaType? = nil) async -> LookupResult {
    var last = LookupResult.empty
    for await result in searchAsItArrives(text, medium: medium) { last = result }
    return last
  }

  /// The same search, answered as it arrives: the hits ranked so far each time a source
  /// answers, so a slow source (Open Library can take 15 s) never holds back the others. The
  /// last result has every answer (`isComplete`). Dropping the stream drops the search.
  public func searchAsItArrives(_ text: String, medium: MediaType? = nil)
    -> AsyncStream<LookupResult>
  {
    AsyncStream { continuation in
      let task = Task {
        await answer(text, medium: medium, into: continuation)
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  private func answer(
    _ text: String, medium: MediaType?, into continuation: AsyncStream<LookupResult>.Continuation
  ) async {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard query.count >= Self.minimumQueryLength else {
      continuation.yield(.empty)
      return
    }
    if LinkResolver.url(from: query) != nil {
      let link = await links.resolve(query)
      continuation.yield(
        LookupResult(
          candidates: link.candidate.map { [$0] } ?? [], someSourcesFailed: link.failed,
          isLink: true))
      return
    }

    let asked = sources.filter { source in medium.map { source.media.contains($0) } ?? true }
    guard !asked.isEmpty else {
      continuation.yield(.empty)
      return
    }
    await withTaskGroup(of: (Int, [Candidate]?).self) { group in
      for (index, source) in asked.enumerated() {
        group.addTask { (index, try? await source.search(query)) }
      }
      // Per source: nil while it hasn't answered, .some(nil) once it failed.
      var answers = [[Candidate]??](repeating: nil, count: asked.count)
      var answered = 0
      for await (index, candidates) in group {
        answers[index] = .some(candidates)
        answered += 1
        var result = Self.ranked(
          answers.compactMap { $0 ?? nil }, query: query, medium: medium,
          someSourcesFailed: answers.contains { $0 == .some(nil) })
        result.isComplete = answered == asked.count
        continuation.yield(result)
      }
    }
  }

  /// The sources' answers (in the sources' order) as one ranked list.
  private static func ranked(
    _ answers: [[Candidate]], query: String, medium: MediaType?, someSourcesFailed: Bool
  ) -> LookupResult {
    let found = answers.map { hits in
      Fame.rated(hits).filter { hit in
        (medium.map { hit.mediaType == $0 } ?? true) && matchesEnough(hit, query)
      }
    }
    let merged = mergeBooks(interleave(found))
    // Best score first; equal scores keep the sources' interleaved order.
    let ordered = merged.enumerated().sorted {
      let (a, b) = (score($0.element, query), score($1.element, query))
      return a != b ? a > b : $0.offset < $1.offset
    }.map(\.element)
    // The caps keep other media in view; with one medium chosen there are none to keep.
    return LookupResult(
      candidates: capPerMedium(ordered, at: medium == nil ? maxPerMedium : maxOfChosenMedium),
      someSourcesFailed: someSourcesFailed)
  }

  /// In "All", at most this many hits of each medium (a podcast show and its episodes are one
  /// medium), so every medium the text names stays in view.
  static let maxPerMedium = 2
  /// With one medium chosen, at most this many of it.
  static let maxOfChosenMedium = 4

  static func capPerMedium(_ candidates: [Candidate], at most: Int) -> [Candidate] {
    var shown: [MediaType: Int] = [:]
    return candidates.filter { candidate in
      shown[candidate.mediaType, default: 0] += 1
      return shown[candidate.mediaType, default: 0] <= most
    }
  }

  /// The same book found by Apple Books and Open Library shows once, where it first appears:
  /// Apple's title and author spelling; Open Library's cover and page (Apple's only when Open
  /// Library has no cover), first-publication year, pages, fiction flag and popularity. Same book: same title, and authors whose
  /// surnames differ by at most two letters ("Dostoievski", "Dostoyevsky"; exact below six).
  static func mergeBooks(_ hits: [Candidate]) -> [Candidate] {
    var result: [Candidate] = []
    for hit in hits {
      guard hit.mediaType == .book,
        let index = result.firstIndex(where: { Self.isSameBook($0, hit) })
      else {
        result.append(hit)
        continue
      }
      let kept = result[index]
      switch (kept.isFromAppleBooks, hit.isFromAppleBooks) {
      case (false, true): result[index] = Self.merge(apple: hit, openLibrary: kept)
      case (true, false): result[index] = Self.merge(apple: kept, openLibrary: hit)
      case (true, true): break  // another Apple edition of a book already shown
      case (false, false): result.append(hit)  // two Open Library works: may be two books
      }
    }
    return result
  }

  private static func isSameBook(_ a: Candidate, _ b: Candidate) -> Bool {
    guard a.mediaType == .book, b.mediaType == .book,
      TextMatch.normalised(a.title) == TextMatch.normalised(b.title)
    else { return false }
    // Without both authors there's no telling: keep them apart.
    guard let first = a.creator.flatMap(TextMatch.surname),
      let second = b.creator.flatMap(TextMatch.surname)
    else { return false }
    return TextMatch.sameSurname(first, second)
  }

  private static func merge(apple: Candidate, openLibrary: Candidate) -> Candidate {
    // Open Library's cover first: Apple's artwork may only be shown beside a way to its store,
    // so it's used only when there's no other. The page goes with the cover, for its credit.
    let cover = openLibrary.coverURL != nil ? openLibrary : apple
    var merged = Candidate(
      title: apple.title, creator: apple.creator, mediaType: .book,
      year: openLibrary.year ?? apple.year, coverURL: cover.coverURL,
      sourceURL: cover.sourceURL ?? apple.sourceURL ?? openLibrary.sourceURL,
      externalID: apple.externalID,
      durationMinutes: apple.durationMinutes ?? openLibrary.durationMinutes,
      pageCount: openLibrary.pageCount ?? apple.pageCount,
      wordCount: openLibrary.wordCount ?? apple.wordCount,
      isFiction: openLibrary.isFiction ?? apple.isFiction,
      genre: openLibrary.genre ?? apple.genre,
      popularity: openLibrary.popularity ?? apple.popularity)
    merged.fame = max(openLibrary.fame ?? 0, apple.fame ?? 0)
    return merged
  }

  static func interleave(_ lists: [[Candidate]]) -> [Candidate] {
    var merged: [Candidate] = []
    var seen = Set<String>()
    for rank in 0..<(lists.map(\.count).max() ?? 0) {
      for list in lists where rank < list.count {
        if seen.insert(list[rank].id).inserted { merged.append(list[rank]) }
      }
    }
    return merged
  }
}

extension Lookup {
  /// Which hit Return should take, so a loose match is never logged by accident:
  /// 1. the first hit whose title *and* creator both appear in what was typed
  ///    ("acquired tesla" → Acquired's "Tesla", not a book called "Tesla"), else
  /// 2. the top hit, if its whole title appears in what was typed
  ///    ("schachnovelle zweig" → "Schachnovelle"), else
  /// 3. `nil`: Return adds the typed text as it is.
  public static func defaultPick(query: String, candidates: [Candidate]) -> Int? {
    let typed = TextMatch.normalised(query)
    let typedWords = Set(TextMatch.words(typed))

    // The title's words, in a row, among what was typed (a slip in a long word allowed).
    let typedList = TextMatch.words(typed)
    func titleMatches(_ candidate: Candidate) -> Bool {
      let title = TextMatch.words(TextMatch.normalised(candidate.title))
      guard !title.isEmpty, title.count <= typedList.count else { return false }
      return (0...(typedList.count - title.count)).contains { start in
        zip(title, typedList[start...]).allSatisfy(TextMatch.alike)
      }
    }
    func creatorMatches(_ candidate: Candidate) -> Bool {
      guard let creator = candidate.creator else { return false }
      return TextMatch.words(TextMatch.normalised(creator)).contains {
        $0.count >= 3 && typedWords.contains($0)
      }
    }

    if let strong = candidates.firstIndex(where: { titleMatches($0) && creatorMatches($0) }) {
      return strong
    }
    if let top = candidates.first, titleMatches(top) { return 0 }
    return nil
  }

  /// How fame weighs against the title: enough to decide between equally good
  /// matches, never enough to beat a better one: the most famous title that only starts with the
  /// text (0.5 + 0.5) stays below the least known exact one (1 + 0.05). Tuned on the benchmark
  /// (0.8 broke that rule; 0.3 measured no better).
  static let fameWeight = 0.5
  /// What a podcast episode gives up, so books and films as close come first. Not a show named
  /// so, nor an episode whose show was typed too ("acquired tesla").
  static let episodePenalty = 0.3
  /// Points for each closeness (`closeness`): exact, starts with it, has all its words, loose.
  static let matchPoints = [1.0, 0.5, 0.4, 0.0]

  /// One number per hit: how well the title matches, plus how well known it is, minus a little
  /// for a podcast episode.
  static func score(_ hit: Candidate, _ query: String) -> Double {
    let isEpisode =
      hit.mediaType == .podcastEpisode && !hit.isPodcastShow && !typedWithCreator(hit, query)
    return matchPoints[closeness(hit, query)] + fameWeight * (hit.fame ?? Fame.least)
      - (isEpisode ? episodePenalty : 0)
  }

  /// How closely a hit matches: its title's `matchRank`, except that typing the whole title
  /// together with its creator ("schachnovelle zweig", "acquired tesla") counts as exact.
  /// A slip in a long word is allowed in both (`TextMatch.alike`).
  static func closeness(_ hit: Candidate, _ query: String) -> Int {
    let rank = matchRank(hit.title, query)
    guard rank > 0 else { return 0 }
    if typedWithCreator(hit, query) || namesTheRest(hit, query) { return 0 }
    return rank
  }

  /// The whole title typed with its creator ("schachnovelle zweig", "acquired tesla").
  static func typedWithCreator(_ hit: Candidate, _ query: String) -> Bool {
    guard matchRank(hit.title, query) > 0, let creator = hit.creator else { return false }
    let typed = TextMatch.words(TextMatch.normalised(query))
    let title = TextMatch.words(TextMatch.normalised(hit.title))
    let creatorWords = TextMatch.words(TextMatch.normalised(creator))
    let extra = typed.filter { word in !title.contains { TextMatch.alike($0, word) } }
    return !title.isEmpty
      && title.allSatisfy({ word in typed.contains { TextMatch.alike($0, word) } })
      && !extra.isEmpty
      && extra.allSatisfy({ word in creatorWords.contains { TextMatch.alike($0, word) } })
  }

  /// A title whose own name comes after another's: a film or book after its series' name ("The
  /// Hunger Games: Sunrise on the Reaping", a title of three words or more, not "…: A Memoir"),
  /// a podcast show after its host's ("Dan Carlin's Hardcore History", not "The Handmaid's
  /// Tale").
  static func namesTheRest(_ hit: Candidate, _ query: String) -> Bool {
    if hit.mediaType == .film || hit.mediaType == .book, let colon = hit.title.range(of: ": ") {
      let rest = String(hit.title[colon.upperBound...])
      if TextMatch.words(TextMatch.normalised(rest)).count >= 3, matchRank(rest, query) == 0 {
        return true
      }
    }
    guard hit.isPodcastShow else { return false }
    let title = TextMatch.words(TextMatch.normalised(hit.title))
    let typed = TextMatch.words(TextMatch.normalised(query))
    guard title.count > typed.count, !typed.isEmpty,
      zip(title.suffix(typed.count), typed).allSatisfy(TextMatch.alike)
    else { return false }
    let owner = title.dropLast(typed.count)
    return owner.last == "s" && owner.count <= 4
  }

  /// Whether a hit shares enough with the text to be shown. Loose on purpose: a
  /// wrong hit shown costs little, a right one dropped costs a lot. Enough is half the typed
  /// words in its title or another of its names, any typed word in its creator's name, or a
  /// title in another alphabet, which can't be compared ("Война и мир" for "war and peace").
  static func matchesEnough(_ hit: Candidate, _ query: String) -> Bool {
    let all = TextMatch.words(TextMatch.normalised(query))
    let typed = all.filter { !smallWords.contains($0) }.nilIfEmpty ?? all
    guard !typed.isEmpty else { return true }
    if hit.title.isLatin != query.isLatin { return true }
    let names = [hit.title] + hit.alsoKnownAs
    if names.contains(where: { name in typed.filter { has(name, $0) }.count * 2 >= typed.count }) {
      return true
    }
    let people = [hit.creator, hit.host].compactMap { $0 }
    return typed.contains { word in people.contains { has($0, word) } }
  }

  /// Words that say little about what's meant, in mull's three languages.
  static let smallWords: Set<String> = [
    "the", "a", "an", "of", "and", "in", "on", "to", "for", "with", "at", "by", "from",
    "le", "la", "les", "l", "un", "une", "des", "de", "du", "d", "et", "en", "au", "aux",
    "der", "die", "das", "den", "dem", "ein", "eine", "einen", "und", "von", "zu", "im", "am",
  ]

  /// A name has the typed word: the same, a word starting with it (still being typed), or, for
  /// four letters or more, one slip apart (two letters swapped included: "dnue") or inside the
  /// name's letters run together ("spiderman" in "Spider-Man").
  private static func has(_ name: String, _ word: String) -> Bool {
    let nameWords = TextMatch.words(TextMatch.normalised(name))
    if nameWords.contains(where: { $0.hasPrefix(word) }) { return true }
    guard word.count >= 4 else { return false }
    return nameWords.contains { TextMatch.editDistance($0, word) <= 1 || swapped($0, word) }
      || nameWords.joined().contains(word)
  }

  /// The same word with two letters next to each other swapped ("godfahter").
  private static func swapped(_ a: String, _ b: String) -> Bool {
    let (a, b) = (Array(a), Array(b))
    guard a.count == b.count else { return false }
    let different = a.indices.filter { a[$0] != b[$0] }
    return different.count == 2 && different[1] == different[0] + 1
      && a[different[0]] == b[different[1]] && a[different[1]] == b[different[0]]
  }

  /// How closely a title matches the query: 0 the same, 1 starts with it, 2 has all its
  /// words, 3 anything else (a source's loose guess, e.g. a subtitle sharing a word).
  static func matchRank(_ title: String, _ query: String) -> Int {
    let (title, query) = (TextMatch.normalised(title), TextMatch.normalised(query))
    let titleWords = TextMatch.words(title)
    let queryWords = TextMatch.words(query)
    if titleWords.count == queryWords.count, zip(titleWords, queryWords).allSatisfy(TextMatch.alike)
    {
      return 0
    }
    if titleWords.count > queryWords.count,
      zip(titleWords, queryWords).allSatisfy(TextMatch.alike)
    {
      return 1
    }
    if !queryWords.isEmpty,
      queryWords.allSatisfy({ typed in titleWords.contains { TextMatch.alike($0, typed) } })
    {
      return 2
    }
    return 3
  }

}

extension Array {
  fileprivate var nilIfEmpty: Self? { isEmpty ? nil : self }
}
