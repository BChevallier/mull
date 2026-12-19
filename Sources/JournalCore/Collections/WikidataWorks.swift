import Foundation

/// An author's books, a director's films and book or film series, from Wikidata, cleaned to what
/// a reasonable person means. Every rule here was
/// found on the collection benchmark (`scripts/live-collections.sh`): change one, run it.
struct WikidataWorks: Sendable {
  let wikidata: WikidataClient
  let transport: any HTTPTransport
  /// Title languages, best first: the app's language, then English.
  let languages: [String]
  /// "Now", for leaving out what isn't out yet.
  let today: Double

  init(transport: any HTTPTransport, languages: [String], now: Date = Date()) {
    self.transport = transport
    wikidata = WikidataClient(transport: transport)
    var languages = languages
    for fallback in ["en", "mul"] where !languages.contains(fallback) { languages.append(fallback) }
    self.languages = languages
    let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
    today =
      Double(parts.year ?? 2026) + Double(parts.month ?? 1) / 13 + Double(parts.day ?? 1) / 400
  }

  /// Languages fetched for every item: the title languages plus the common original ones, so a
  /// German author's untranslated stories keep their German title.
  static let latinScript: Set<String> = [
    "mul", "en", "fr", "de", "es", "it", "pt", "nl", "sv", "da", "nb", "fi", "pl", "cs",
  ]

  private var fetched: [String] {
    Array(Set(languages + ["de", "fr", "es", "it", "ru", "ja", "pt", "nl", "sv", "pl"]))
  }

  // MARK: Authors

  /// Kinds of item that are never one of an author's books.
  static let notABook: Set<String> = [
    "essay", "article", "poem", "short story", "radio drama", "phrase", "bibliography",
    "personal bibliography", "textbook", "letter", "speech", "scholarly article", "film",
    "video game", "literary series", "book series", "novel series", "edition", "manuscript",
    "lecture", "interview", "podcast episode", "web page", "Wikimedia list article",
    "comic book series", "series of creative works", "fictional universe", "translation",
    "review", "editorial", "newspaper article", "magazine article", "foreword", "afterword",
    "preface", "song", "musical work", "television series", "album", "chapter", "doctoral thesis",
    "thesis", "academic thesis", "patent", "painting", "photograph", "quotation", "audio drama",
    "audiobook", "radio program", "webcomic", "comic", "comic strip", "literary cycle",
    "literary tetralogy", "literary trilogy", "TED talk", "version, edition or translation",
    "individual copy of a book", "theatrical production", "fictional human", "human",
  ]
  static let fictionForms: Set<String> = [
    "novel", "novella", "novelette", "short story collection", "children's book", "short novel",
    "epistolary novel", "picture book", "graphic novel",
  ]
  /// Selections and gatherings made by publishers, not books the author wrote as such.
  nonisolated(unsafe) static let compilation =
    /(?i)\b(essays|correspondence|correspondance|letters|journals|notebooks|carnets|selected|collected|complete|best|anthology|omnibus|box set|boxed set|collection|trilogy|works|stories of|and other stories|and other essays|essays of|reader)\b/

  /// The author's books, and whether Open Library answered (`isComplete`): without it the list
  /// is a best guess, kept on first collect but not by a refresh. Apple's sales check is a
  /// best-effort filter it often throttles: its failure doesn't hold a refresh back.
  func authorBooks(_ authorID: String, name: String) async throws
    -> (slots: [CollectionSlot], isComplete: Bool)
  {
    // The author first: the languages they wrote in decide which titles to fetch. The works'
    // list leaves out editions and translations (most of a classic author's items).
    async let workIDs = wikidata.items(
      with: "P50=\(authorID) -haswbstatement:P629 -haswbstatement:P31=Q3331189")
    let person = try await wikidata.entities([authorID], languages: languages)[authorID]
    // The languages they wrote in (or their mother tongue); "spoken" is too broad (Zweig spoke
    // Spanish, but his Spanish titles are translations).
    let wrote = ["P6886", "P103"].flatMap { person?.ids($0) ?? [] }
    let own = wrote.isEmpty ? person?.ids("P1412") ?? [] : wrote
    let ownCodes = try await codes(of: Set(own))
    let wroteIn = Set(own.compactMap { ownCodes[$0] })
    let authorLanguages = wroteIn.union(["en"])
    let works = try await wikidata.entities(
      try await workIDs, languages: Array(Set(languages + authorLanguages)))
    let kinds = try await wikidata.englishLabels(
      Array(Set(works.values.flatMap { $0.ids("P31") + $0.ids("P7937") + $0.ids("P136") })))
    let languageCodes = try await codes(of: Set(works.values.flatMap { $0.ids("P407") }))
    let notable = Set(person?.ids("P800") ?? [])

    // How often each work was published (Open Library) and whether Apple sells it: two bulk
    // requests and one, never a request per title.
    let openLibrary = OpenLibraryCatalog(transport: transport)
    async let byID = openLibrary.works(works.values.flatMap { $0.strings("P648") })
    async let theirWorks = openLibrary.authorWorks(keys: person?.strings("P648") ?? [], name: name)
    let apple = AppleBooksCatalog(transport: transport, author: name, maxTitleChecks: 0)
    // A catalog that can't be reached counts as having nothing, and the answer as incomplete.
    var isComplete = true
    let recorded: [String: OpenLibraryCatalog.Record]
    let listedWorks: [OpenLibraryCatalog.Work]
    do {
      recorded = try await byID
    } catch {
      recorded = [:]
      isComplete = false
    }
    do {
      listedWorks = try await theirWorks
    } catch {
      listedWorks = []
      isComplete = false
    }
    let listed = OpenLibraryCatalog.byTitle(listedWorks)
    func records(_ work: WikidataEntity) -> [OpenLibraryCatalog.Record] {
      work.strings("P648").compactMap { recorded[$0] }
        + work.allTitles.flatMap(Self.lookupKeys).compactMap { listed[$0] }
    }
    func published(_ work: WikidataEntity) -> OpenLibraryCatalog.Record? {
      records(work).max { $0.editions < $1.editions }
    }
    let readerCodes = Set(languages.compactMap { Self.openLibraryLanguage[$0] })
    // Known to write in another language than the reader's (no language on Wikidata isn't).
    let writesElsewhere = !wroteIn.isEmpty && wroteIn.isDisjoint(with: languages)
    let openLibraryAnswered = !recorded.isEmpty || !listedWorks.isEmpty

    let top = works.values.map(\.wikipediaCount).max() ?? 0
    let wellKnown = max(3, Int((Double(top) * 0.08).rounded()))
    var kept: [Kept] = []
    for work in works.values {
      let types = Set(work.ids("P31").compactMap { kinds[$0] })
      let forms = Set(work.ids("P7937").compactMap { kinds[$0] })
      let genres = Set(work.ids("P136").compactMap { kinds[$0] })
      let known = work.wikipediaCount >= wellKnown || notable.contains(work.id)
      let record = published(work)
      let editions = record?.editions ?? 0

      // Editions, translations and things that are never a book.
      if work.has("P629") || types.contains("version, edition or translation") { continue }
      if work.has("P655") && !known { continue }
      if !types.isEmpty && types.isSubset(of: Self.notABook) { continue }
      // An anthology they edited ("Birthday Stories") isn't their book.
      if forms.contains("anthology") || types.contains("anthology")
        || work.ids("P98").contains(authorID)
      {
        continue
      }
      // Derived from one of their own works by someone else ("Pride and Prejudice and Zombies"):
      // not theirs.
      if work.ids("P144").contains(where: { works[$0] != nil }), work.ids("P50").first != authorID {
        continue
      }
      // A title the reader can read: their language, or the original in Latin script.
      guard let title = readableTitle(work, original: authorLanguages) else { continue }
      // An author writing in another language: a work few know must exist in the reader's
      // ("Uten Enten", Murakami's untranslated travel book, has three Wikipedia articles).
      if writesElsewhere, openLibraryAnswered, work.wikipediaCount < 2 * wellKnown,
        !notable.contains(work.id),
        !records(work).contains(where: { !$0.languages.isDisjoint(with: readerCodes) })
      {
        continue
      }
      if !known, title.firstMatch(of: Self.compilation) != nil { continue }
      if !known, genres.contains("essay"), forms.isDisjoint(with: Self.fictionForms) { continue }
      let workLanguages = Set(work.ids("P407").compactMap { languageCodes[$0] })
      if !known, !workLanguages.isEmpty, workLanguages.isDisjoint(with: authorLanguages) {
        continue
      }

      // A story or novella first printed in a magazine or collection is a book of its own only
      // if it was published as one: several editions, or sold alone and well known.
      let piece =
        work.has("P1433")
        || (!forms.isEmpty && forms.isSubset(of: ["short story", "novelette", "novella"]))
      var sold: AppleBooksCatalog.Sale?
      if piece {
        // Stories sold one by one as ebooks prove nothing (out-of-copyright authors have them
        // all): only several printed editions make a story its own book.
        if editions < 3 { continue }
      } else if !known && editions < 2 {
        // Little known and barely published: a book only if Apple sells it.
        sold = await apple.sale([title] + work.allTitles)
        guard sold != nil else { continue }
      }
      let year =
        work.published.map { Int($0) } ?? record?.firstYear
        ?? sold?.year
      kept.append(
        Kept(
          entity: work, title: title, year: year, weight: work.wikipediaCount * 100 + editions,
          known: known))
    }
    kept = try await dated(kept, wellKnown: wellKnown)
    if kept.contains(where: { $0.year == nil }) { kept = await appleDated(kept, author: name) }
    let books = withoutDuplicates(kept).map { work in
      var slot = slot(work.entity, year: work.year, mediaType: .book)
      slot.coverURL = published(work.entity)?.coverURL
      slot.title = work.title
      slot.otherTitles = work.entity.allTitles.filter { $0 != work.title }
      return slot
    }
    // Every title Wikidata has, kept or left out on purpose (an anthology they edited).
    let wikidataTitles = works.values.flatMap(\.allTitles) + books.map(\.title)
    let missing =
      wroteIn.isDisjoint(with: languages)
      ? []
      : missingBooks(
        listedWorks, besides: wikidataTitles, author: name, readerCodes: readerCodes,
        english: wroteIn.contains("en"))
    let sorted = (books + missing).sorted {
      ($0.year ?? 9999, $0.title) < ($1.year ?? 9999, $1.title)
    }
    return (sorted, isComplete)
  }

  /// Books Wikidata has no item for ("The Money Culture"), from the author's Open Library list:
  /// only for authors writing in the reader's language (elsewhere Open Library's list is mostly
  /// the originals and translations of books already there), and only theirs, in that language,
  /// published as often as their usual books (a third of their third most published) and not a
  /// gathering of other books.
  private func missingBooks(
    _ listed: [OpenLibraryCatalog.Work], besides titles: [String], author: String,
    readerCodes: Set<String>, english: Bool
  ) -> [CollectionSlot] {
    let theirs = listed.filter(\.isTheirs)
    let editions = theirs.map(\.record.editions).sorted(by: >)
    let bar = max(5, (editions.count > 2 ? editions[2] : 0) / 3)
    var seen = Set(titles.flatMap(Self.lookupKeys))
    let byThem = " by " + (TextMatch.surname(of: author) ?? TextMatch.normalised(author))
    var found: [CollectionSlot] = []
    for work in theirs where work.record.editions >= bar {
      guard let year = work.record.firstYear, Double(year) <= today,
        !work.record.languages.isDisjoint(with: readerCodes),
        work.title.isLatin,
        work.title.firstMatch(of: Self.compilation) == nil,
        work.title.firstMatch(of: Self.gathering) == nil,
        !TextMatch.normalised(work.title).contains(byThem)
      else { continue }
      let keys = Self.lookupKeys(work.title)
      guard seen.isDisjoint(with: keys) else { continue }
      seen.formUnion(keys)
      found.append(
        CollectionSlot(
          // The ID search gives a logged book, so logging it from search lights this slot.
          id: SourceID.openLibrary.id("/works/\(work.id)"),
          title: Self.titleCased(work.title, english: english), mediaType: .book,
          year: year, url: URL(string: "https://openlibrary.org/works/\(work.id)"),
          coverURL: work.record.coverURL))
    }
    return found
  }

  /// Open Library's codes for the app's languages.
  static let openLibraryLanguage = [
    "en": "eng", "fr": "fre", "de": "ger", "es": "spa", "it": "ita", "pt": "por", "nl": "dut",
  ]

  /// Open Library titles that join or split books: "Liar's Poker / The Big Short", "Oathbringer
  /// part 1", "Road to Wigan Pier Illustrated Edition". (A title naming its author, "… by George
  /// Orwell", is left out where it's checked.)
  nonisolated(unsafe) static let gathering =
    /(?i)( \/ | & |\[\d|\b(part|volume|vol\.|book) \d|\b(illustrated|edition|annotated|unabridged|abridged|summary|study guide)\b)/

  /// "The money culture" as a title: Open Library keeps whatever case a cataloguer typed, and
  /// files some titles under their noun ("New New Thing, The"). English titles get title case;
  /// others ("Die Welt von gestern") only a capital first letter.
  static func titleCased(_ title: String, english: Bool) -> String {
    var title = title
    if let match = title.firstMatch(of: /^(.+),\s*((?i:the|a|an))\s*$/) {
      title = "\(match.output.2) \(match.output.1)"
    }
    let small: Set<String> = [
      "a", "an", "the", "and", "but", "or", "nor", "for", "of", "on", "at", "to", "in", "by",
      "with", "from", "as",
    ]
    var first = true
    return title.split(separator: " ", omittingEmptySubsequences: false).map { word in
      defer { first = false }
      let lower = word.lowercased()
      if !first, !english || small.contains(lower) { return english ? lower : String(word) }
      guard let head = word.first, head.isLowercase else { return String(word) }
      return head.uppercased() + word.dropFirst()
    }.joined(separator: " ")
  }

  /// Keys to look a title up in another source by: also the part before a subtitle
  /// ("Boomerang: Travels in the New Third World" is listed as "Boomerang").
  static func lookupKeys(_ title: String) -> Set<String> {
    lookups.value(title, keys)
  }

  private static let lookups = Memo<String, Set<String>>()

  private static func keys(_ title: String) -> Set<String> {
    var keys = TitleKey.variants(title)
    if let colon = title.range(of: ": ") {
      keys.insert(TitleKey.of(String(title[..<colon.lowerBound])))
    }
    return keys
  }

  private struct Kept {
    let entity: WikidataEntity
    let title: String
    var year: Int?
    /// How strongly it's a book of its own: Wikipedias, then editions.
    let weight: Int
    let known: Bool
  }

  /// In the reader's language, else the original language if written in Latin letters (a
  /// title the reader can't read is no use on a wall).
  private func readableTitle(_ work: WikidataEntity, original: Set<String>) -> String? {
    for language in languages {
      guard let title = work.labels[language] else { continue }
      // A title in a Latin-script language (or language-neutral) must be in Latin letters:
      // Wikidata has Japanese text in some English labels.
      if Self.latinScript.contains(language), !title.isLatin {
        continue
      }
      return valid(title)
    }
    for language in original.sorted() {
      if let title = work.labels[language], title.isLatin {
        return valid(title)
      }
    }
    return nil
  }

  private func valid(_ title: String) -> String? {
    title.isEmpty || title.wholeMatch(of: /Q\d+/) != nil ? nil : title
  }

  /// Undated works get their inception or first edition's date; a work nothing dates and few
  /// know is a fragment or a stray translation.
  private func dated(_ kept: [Kept], wellKnown: Int) async throws -> [Kept] {
    let undated = kept.filter { $0.year == nil }.map(\.entity)
    guard !undated.isEmpty else { return kept }
    let editions = try await wikidata.entities(
      Array(Set(undated.flatMap { $0.ids("P747") }).prefix(200)), props: "claims",
      languages: ["en"])
    return kept.compactMap { work in
      guard work.year == nil else { return work }
      var work = work
      let first = ([work.entity.founded] + work.entity.ids("P747").map { editions[$0]?.published })
        .compactMap { $0 }.min()
      work.year = first.map { Int($0) }
      return work.year == nil && !work.known ? nil : work
    }
  }

  /// Well-known works still without a date: Apple's first release, for at most three.
  private func appleDated(_ kept: [Kept], author: String) async -> [Kept] {
    let apple = AppleBooksCatalog(transport: transport, author: author, maxTitleChecks: 3)
    var result: [Kept] = []
    for var work in kept {
      if work.year == nil {
        work.year = await apple.sale([work.title] + work.entity.allTitles)?.year
      }
      result.append(work)
    }
    return result
  }

  /// One slot per book. The same title twice, or the same words in another order ("End of the
  /// World and Hard-boiled Wonderland"), keeps the strongest. A little-known item whose title
  /// contains another kept title ("The Annotated Pride and Prejudice", "1Q84 Book 1") is an
  /// edition of it.
  private func withoutDuplicates(_ kept: [Kept]) -> [Kept] {
    let strongest = kept.sorted { $0.weight > $1.weight }
    var result: [Kept] = []
    var seen: [Set<String>] = []
    for work in strongest {
      let key = TitleKey.of(work.title)
      let words = Set(key.split(separator: " ").map(String.init))
      let keys = TitleKey.variants(work.title)
      if seen.contains(where: { !$0.isDisjoint(with: keys) }) { continue }
      if result.contains(where: {
        Set(TitleKey.of($0.title).split(separator: " ").map(String.init)) == words
      }) {
        continue
      }
      if !work.known,
        result.contains(where: { other in
          let otherKey = TitleKey.of(other.title)
          return otherKey != key && other.known
            && " \(key) ".contains(" \(otherKey) ")
        })
      {
        continue
      }
      result.append(work)
      seen.append(keys)
    }
    return result
  }

  // MARK: Directors

  static let filmKinds: Set<String> = [
    "film", "feature film", "animated feature film", "animated film", "documentary film",
    "television film", "3D film", "live-action/animated film", "drama film", "silent film",
    "sound film", "musical film", "anime film", "black-and-white film", "IMAX film",
  ]
  static let notAFeature: Set<String> = [
    "short film", "television series episode", "music video", "television series", "miniseries",
    "web series", "advertisement", "segment of a film", "anthology film segment",
    "television pilot", "film project", "unfinished film", "short animated film", "video",
    "commercial", "trailer", "animated short film", "television special",
  ]

  func directorFilms(_ directorID: String) async throws -> [CollectionSlot] {
    let ids = try await wikidata.items(with: "P57=\(directorID)")
    let films = try await wikidata.entities(ids, languages: fetched)
    let kinds = try await wikidata.englishLabels(
      Array(Set(films.values.flatMap { $0.ids("P31") })))
    let top = films.values.map(\.wikipediaCount).max() ?? 0
    let wellKnown = max(3, Int((Double(top) * 0.1).rounded()))
    var kept: [(Int, CollectionSlot)] = []
    for film in films.values {
      let types = Set(film.ids("P31").compactMap { kinds[$0] })
      if !types.isDisjoint(with: Self.notAFeature), !types.contains("feature film") { continue }
      if types.isDisjoint(with: Self.filmKinds), !types.contains(where: { $0.contains("film") }) {
        continue
      }
      if let minutes = film.minutes, minutes < 40 { continue }
      if film.minutes == nil, film.wikipediaCount < wellKnown { continue }
      if let published = film.published, published > today { continue }
      let slot = slot(film, year: film.published.map { Int($0) }, mediaType: .film)
      if slot.title.wholeMatch(of: /Q\d+/) != nil { continue }
      kept.append((film.wikipediaCount, slot))
    }
    return deduplicated(kept.sorted { $0.0 > $1.0 }.map(\.1)).sorted {
      ($0.year ?? 9999, $0.title) < ($1.year ?? 9999, $1.title)
    }
  }

  // MARK: Series

  /// A book or film series' entries in series order: the numbered ones (the series' own "has
  /// parts" list or the entries' "part of the series" numbers), with the author's own novellas
  /// published within the run slotted in by date (Edgedancer between books 2 and 3).
  /// Sub-series expand in place (Mistborn's two eras).
  /// A series' entries in order, each with its place in the series ("#2"): Wikidata's series
  /// number when it gives whole ones (a novella at 2.5 gets none), else its place in this order.
  func seriesEntries(_ seriesID: String, mediaType: MediaType) async throws -> [CollectionSlot] {
    let entries = try await entries(of: seriesID, mediaType: mediaType, depth: 0)
    func whole(_ entry: Entry) -> Int? {
      entry.ordinal.flatMap { $0 == $0.rounded() && $0 >= 1 && $0 < 1000 ? Int($0) : nil }
    }
    let ownNumbers = entries.contains { whole($0) != nil }
    return entries.enumerated().map { index, entry in
      var slot = entry.slot
      slot.number = ownNumbers ? whole(entry) : index + 1
      return slot
    }
  }

  private struct Entry {
    var slot: CollectionSlot
    var date: Double?
    var ordinal: Double?
    var links: Int
    var forms: Set<String>
    var authors: Set<String>
    var printedElsewhere: Bool
    var partOf: Set<String>
    var id: String
  }

  private func entries(of seriesID: String, mediaType: MediaType, depth: Int) async throws
    -> [Entry]
  {
    let series = try await wikidata.entities([seriesID], languages: languages)[seriesID]
    let listed = series?.numberedParts ?? []
    let listedOrdinal = Dictionary(
      listed.compactMap { part in part.ordinal.map { (part.id, $0) } },
      uniquingKeysWith: { first, _ in first })
    let ids = Set(listed.map(\.id)).union(try await wikidata.items(with: "P179=\(seriesID)"))
    let parts = try await wikidata.entities(Array(ids), languages: fetched)
    let kinds = try await wikidata.englishLabels(
      Array(Set(parts.values.flatMap { $0.ids("P31") + $0.ids("P7937") })))
    // Where companions were first printed: in the author's own collection, or someone else's.
    let hosts = try await wikidata.entities(
      Array(Set(parts.values.flatMap { $0.ids("P1433") })), props: "claims", languages: ["en"])

    var found: [Entry] = []
    for part in parts.values {
      let types = Set(part.ids("P31").compactMap { kinds[$0] })
      let forms = Set(part.ids("P7937").compactMap { kinds[$0] })
      let ordinal = listedOrdinal[part.id] ?? part.ordinal(inSeries: seriesID)
      if part.has("P629") || types.contains("version, edition or translation") { continue }
      if types.contains("unpublished work") { continue }
      if let published = part.published, published > today { continue }
      let blob = types.joined(separator: " ").lowercased()
      guard
        ["work", "book", "novel", "film", "series", "trilogy", "novella"].contains(
          where: blob.contains)
      else { continue }

      if Self.isSeries(types), depth < 2 {
        // A sub-series: its entries, in its own order, at this entry's place.
        let inner = try await entries(of: part.id, mediaType: mediaType, depth: depth + 1)
        let place = ordinal ?? 1000 + (part.published ?? 9999)
        for (index, var entry) in inner.enumerated() {
          entry.ordinal = place + Double(index + 1) / 1000
          found.append(entry)
        }
        continue
      }
      if mediaType == .film {
        let isShort = types.contains { $0.contains("short") }
        if !types.isDisjoint(with: ["film project", "television special", "television film"])
          || isShort, !types.contains("feature film")
        {
          continue
        }
        if !types.contains(where: { $0.contains("film") }) { continue }
      } else if ["film", "television", "video game", "comic"].contains(where: blob.contains) {
        continue
      }
      let authors = Set(part.ids("P50"))
      let printedElsewhere = part.ids("P1433").contains { host in
        Set(hosts[host]?.ids("P50") ?? []).isDisjoint(with: authors)
      }
      found.append(
        Entry(
          slot: slot(part, year: part.published.map { Int($0) }, mediaType: mediaType),
          date: part.published, ordinal: ordinal, links: part.wikipediaCount, forms: forms,
          authors: authors, printedElsewhere: printedElsewhere, partOf: Set(part.ids("P361")),
          id: part.id))
    }
    return depth > 0 ? found : ordered(cleaned(found))
  }

  static func isSeries(_ types: Set<String>) -> Bool {
    let words = [
      "series", "trilogy", "tetralogy", "saga", "sequence", "cycle", "pentalogy", "duology",
    ]
    return types.contains { type in words.contains { type.lowercased().contains($0) } }
  }

  private func cleaned(_ found: [Entry]) -> [Entry] {
    let numbered = found.filter { $0.ordinal != nil }
    let datedOrdinals = Set(numbered.filter { $0.date != nil }.compactMap(\.ordinal))
    let runDates = numbered.compactMap(\.date)
    let runAuthors = numbered.reduce(into: Set<String>()) { $0.formUnion($1.authors) }
    let members = Set(found.map(\.id))
    let top = found.map(\.links).max() ?? 0
    return found.filter { entry in
      // The six inner "books" of The Lord of the Rings share numbers with its three volumes.
      if let ordinal = entry.ordinal, entry.date == nil, datedOrdinals.contains(ordinal) {
        return false
      }
      if !entry.partOf.isDisjoint(with: members) { return false }
      // Half-numbered entries are novellas, not 800-word extras ("Harry Potter prequel", 0.5).
      if let ordinal = entry.ordinal, ordinal != ordinal.rounded(.down),
        entry.ordinal.map({ $0 < 1000 }) == true,
        entry.forms.isDisjoint(with: ["novella", "novel", "novelette"])
      {
        return false
      }
      if entry.slot.title.hasSuffix(")"),
        entry.slot.title.firstMatch(of: /(?i)\((part|volume|book|vol\.?) [\w\d]+\)$/) != nil
      {
        return false
      }
      if numbered.count >= 2, entry.ordinal == nil {
        // A companion novella by the series' author, within the run, not printed elsewhere.
        guard let date = entry.date, let first = runDates.min(), let last = runDates.max()
        else { return false }
        return entry.forms.contains("novella") && !entry.printedElsewhere
          && !entry.authors.isDisjoint(with: runAuthors) && (first...last).contains(date)
      }
      if entry.ordinal == nil, entry.links < max(2, Int((Double(top) * 0.1).rounded())) {
        return false
      }
      return true
    }
  }

  private func ordered(_ entries: [Entry]) -> [Entry] {
    let numbered = entries.compactMap { entry in
      entry.ordinal.flatMap { ordinal in entry.date.map { ($0, ordinal) } }
    }
    func place(_ entry: Entry) -> Double {
      if let ordinal = entry.ordinal { return ordinal }
      if numbered.isEmpty { return 500 + (entry.date ?? 9999) / 10_000 }
      let before = numbered.filter { $0.0 <= (entry.date ?? 0) }.map(\.1)
      return (before.max() ?? 0) + 0.5
    }
    var seen = Set<String>()
    return entries.sorted { (place($0), $0.date ?? 9999) < (place($1), $1.date ?? 9999) }
      .filter { seen.insert(TitleKey.of($0.slot.title)).inserted }
  }

  // MARK: Shared

  private func codes(of languages: Set<String>) async throws -> [String: String] {
    guard !languages.isEmpty else { return [:] }
    let items = try await wikidata.entities(Array(languages), props: "claims", languages: ["en"])
    return items.compactMapValues { item in
      item.strings("P424").first.flatMap(Self.baseLanguage)
    }
  }

  /// "pt-br" → "pt"; `nil` for an empty or malformed code.
  static func baseLanguage(_ code: String) -> String? {
    code.split(separator: "-").first.map(String.init)
  }

  /// Titled in the app's language (or English), else any language.
  private func slot(_ entity: WikidataEntity, year: Int?, mediaType: MediaType) -> CollectionSlot {
    let title =
      entity.label(in: languages) ?? entity.labels.values.sorted().first ?? entity.id
    return CollectionSlot(
      id: SourceID.wikidata.id(entity.id), title: title,
      otherTitles: entity.allTitles.filter { $0 != title }, mediaType: mediaType, year: year,
      durationMinutes: entity.minutes.map { Int($0.rounded()) },
      url: URL(string: "https://www.wikidata.org/wiki/\(entity.id)"),
      // A film's free poster from Commons; books get Open Library's cover instead.
      coverURL: mediaType == .film ? WikidataFilmSource.commonsPoster(entity) : nil)
  }

  /// One slot per work: the same title twice (a duplicate item) keeps the first.
  private func deduplicated(_ slots: [CollectionSlot]) -> [CollectionSlot] {
    var seen = Set<String>()
    return slots.filter { slot in
      let keys = TitleKey.variants(slot.title)
      guard seen.isDisjoint(with: keys) else { return false }
      seen.formUnion(keys)
      return true
    }
  }
}
