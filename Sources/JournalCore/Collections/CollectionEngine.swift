import Foundation

/// From a typed name to a whole collection: every episode of a podcast or series, an author's
/// books, a director's films, a book or film series in order.
/// "The heart of the app": what comes back must be what a reasonable person means, nothing
/// missing, nothing silly. Measured by `scripts/live-collections.sh`.
public struct CollectionEngine: Sendable {
  private let transport: any HTTPTransport
  private let languages: [String]
  private let now: Date

  public init(
    transport: any HTTPTransport = URLSessionTransport(timeout: 30),
    languages: [String] = Locale.preferredLanguages.map {
      String($0.split(separator: "-")[0])
    },
    now: Date = Date()
  ) {
    self.transport = transport
    self.languages = languages
    self.now = now
  }

  private var works: WikidataWorks {
    WikidataWorks(transport: transport, languages: languages, now: now)
  }
  private var wikidata: WikidataClient { WikidataClient(transport: transport) }

  /// The collection of that kind the name means, `nil` when there's none (or nothing clean).
  public func collect(_ name: String, as kind: CollectionKind) async throws -> FoundCollection? {
    switch kind {
    case .author: try await author(name)
    case .director: try await director(name)
    case .bookSeries: try await series(name, mediaType: .book)
    case .filmSeries: try await series(name, mediaType: .film)
    case .podcast: try await podcast(name)
    case .series: try await tvSeries(name)
    case .list: nil
    }
  }

  // MARK: Offer

  /// The one collection the typed text names, if it names one closely: a writer's or director's
  /// full name, a book or film series, a podcast or series among the search hits. `nil` for a
  /// loose search (it stays about single items) or another medium than the one chosen.
  public func offer(for text: String, hits: [Candidate], medium: MediaType?) async
    -> CollectionOffer?
  {
    Self.chosenOffer(
      named: await namedOffer(for: text, medium: medium), text: text, hits: hits, medium: medium,
      isLink: false)
  }

  /// The one "Collect" row: a writer, director or series named as typed (`namedOffer`), else a
  /// podcast or series among the hits; none for a pasted link (it names one item).
  public static func chosenOffer(
    named: CollectionOffer?, text: String, hits: [Candidate], medium: MediaType?, isLink: Bool
  ) -> CollectionOffer? {
    guard !isLink else { return nil }
    return named ?? showOffer(for: text, hits: hits, medium: medium)
  }

  /// A podcast or series among the search hits named exactly as typed.
  public static func showOffer(for text: String, hits: [Candidate], medium: MediaType?)
    -> CollectionOffer?
  {
    let typed = TitleKey.of(text)
    for hit in hits where names(hit.title, typed) {
      guard let offer = CollectionOffer(show: hit),
        medium == nil || medium == offer.kind.mediaType
      else { continue }
      return offer
    }
    return nil
  }

  /// A show's title names what was typed: the same, or with its host's name in front ("Dan
  /// Carlin's Hardcore History" for "hardcore history").
  static func names(_ title: String, _ typed: String) -> Bool {
    let key = TitleKey.of(title)
    guard key != typed else { return true }
    guard key.hasSuffix(" " + typed) else { return false }
    let owner = key.dropLast(typed.count + 1).split(separator: " ")
    return owner.last == "s" && owner.count <= 4
  }

  /// A TV series at least this well known (TVmaze's weight, 0–100) beats a podcast of the same
  /// name: "Breaking Bad" (100) is the series, "Serial" (35) the podcast.
  static let wellKnownSeries = 80.0

  /// A writer, director, book series or film series named as typed (Wikidata), else a podcast or
  /// TV series of that name.
  public func namedOffer(for text: String, medium: MediaType?) async -> CollectionOffer? {
    let typed = TitleKey.of(text)
    guard !typed.isEmpty else { return nil }
    func allowed(_ kind: CollectionKind) -> Bool { medium == nil || medium == kind.mediaType }

    // A person or a series by that name, the better known if both ("Harry Potter" is a book
    // series and a little-known writer; "The Godfather" Puzo's novels and Coppola's films).
    guard !Task.isCancelled else { return nil }
    async let person = person(named: text, typed: typed, allowed: allowed)
    async let books =
      allowed(.bookSeries) ? try? findSeries(text, mediaType: .book, exactly: true) : nil
    async let films =
      allowed(.filmSeries) ? try? findSeries(text, mediaType: .film, exactly: true) : nil
    let series = [(CollectionKind.bookSeries, await books), (.filmSeries, await films)]
      .compactMap { kind, found in
        found.map { (CollectionOffer(kind: kind, title: $0.title, sourceID: $0.id), $0.wikis) }
      }
    if let best = ([await person].compactMap { $0 } + series).max(by: { $0.1 < $1.1 })?.0 {
      return best
    }
    return await showOffer(for: text, typed: typed, allowed: allowed)
  }

  /// A podcast (Apple) or TV series (TVmaze) named as typed, asked for directly: among the
  /// search hits, books and films come first and push shows out of sight.
  private func showOffer(
    for text: String, typed: String, allowed: (CollectionKind) -> Bool
  ) async -> CollectionOffer? {
    let (askApple, askTVmaze) = (allowed(.podcast), allowed(.series))
    async let podcasts =
      askApple ? (try? ITunesPodcastSource(transport: transport).shows(text)) ?? [] : []
    async let shows =
      askTVmaze ? (try? TVmazeSeriesSource(transport: transport).search(text)) ?? [] : []
    let podcast = await podcasts.first { Self.names($0.title, typed) }
    let series = await shows.first {
      $0.mediaType == .series && $0.isShow && TitleKey.of($0.title) == typed
    }
    func offer(_ hit: Candidate, _ kind: CollectionKind) -> CollectionOffer {
      CollectionOffer(show: hit)
        ?? CollectionOffer(kind: kind, title: hit.title, sourceID: hit.externalID ?? hit.title)
    }
    switch (podcast, series) {
    case (let podcast?, let series?):
      return (series.popularity ?? 0) >= Self.wellKnownSeries
        ? offer(series, .series) : offer(podcast, .podcast)
    case (let podcast?, nil): return offer(podcast, .podcast)
    case (nil, let series?): return offer(series, .series)
    case (nil, nil): return nil
    }
  }

  /// The collection an offer names, built from its sources.
  public func collect(_ offer: CollectionOffer) async throws -> FoundCollection? {
    let slots: [CollectionSlot]
    var cover: URL?
    var isComplete = true
    switch offer.kind {
    case .author:
      async let photo = portrait(of: offer.sourceID)
      (slots, isComplete) = try await works.authorBooks(offer.sourceID, name: offer.title)
      cover = try await photo
    case .director:
      async let photo = portrait(of: offer.sourceID)
      slots = try await works.directorFilms(offer.sourceID)
      cover = try await photo
    case .bookSeries:
      slots = try await works.seriesEntries(offer.sourceID, mediaType: .book)
      cover = Self.firstCover(slots)
    case .filmSeries:
      slots = try await works.seriesEntries(offer.sourceID, mediaType: .film)
      cover = Self.firstCover(slots)
    case .podcast: return try await podcast(offer.title, id: offer.sourceID)
    case .series: return try await tvSeries(offer.title, id: offer.sourceID)
    case .list: return nil
    }
    guard !slots.isEmpty else { return nil }
    var found = FoundCollection(
      kind: offer.kind, title: offer.title, sourceID: SourceID.wikidata.id(offer.sourceID),
      slots: slots, coverURL: cover)
    found.isComplete = isComplete
    return found
  }

  // MARK: Voices

  /// A voice's picture: a writer's or director's photo on Commons (free images only), a
  /// podcast's artwork, a TV show's poster; `nil` for channels and sites, or when nothing
  /// named exactly so is found (initials show instead), and when a source can't be reached.
  public func picture(forVoice name: String, kind: CreatorKind) async -> URL? {
    (try? await lookUpPicture(forVoice: name, kind: kind)) ?? nil
  }

  /// The same, telling "not found" (`nil`) from a source that couldn't be reached (throws):
  /// only the first is final.
  public func lookUpPicture(forVoice name: String, kind: CreatorKind) async throws -> URL? {
    let typed = TitleKey.of(name)
    guard !typed.isEmpty else { return nil }
    switch kind {
    case .author, .director:
      let words = kind == .author ? Self.writerWords : Self.directorWords
      guard let hit = try await person(name, described: words),
        TitleKey.of(hit.label ?? "") == typed
      else { return nil }
      return try await portrait(of: hit.id)
    case .host:
      let shows = try await ITunesPodcastSource(transport: transport).shows(name)
      return shows.first { Self.names($0.title, typed) }?.coverURL
    case .creator:
      let shows = try await TVmazeSeriesSource(transport: transport).search(name)
      return shows.first { $0.isShow && TitleKey.of($0.title) == typed }?.coverURL
    case .channel, .site:
      return nil
    }
  }

  // MARK: Covers

  /// A writer's or director's photo on Commons (only free images are there), `nil` without one.
  private func portrait(of personID: String) async throws -> URL? {
    let person = try await wikidata.entities([personID], props: "claims", languages: ["en"])[
      personID]
    return person?.strings("P18").first.flatMap(WikidataFilmSource.commonsFile)
  }

  /// A series' cover: its first book's or film's, else the first in order that has one.
  static func firstCover(_ slots: [CollectionSlot]) -> URL? {
    slots.lazy.compactMap(\.coverURL).first
  }

  /// A writer or director named exactly so (a human: a fictional character's description can name
  /// an author too), with how many Wikipedias have them.
  private func person(
    named text: String, typed: String, allowed: (CollectionKind) -> Bool
  ) async -> (CollectionOffer, Int)? {
    let named = ((try? await wikidata.search(text, limit: 10)) ?? []).filter { hit in
      [hit.label, hit.match?.text].contains { TitleKey.of($0 ?? "") == typed }
    }
    guard !named.isEmpty,
      let items = try? await wikidata.entities(
        named.map(\.id), props: "claims|sitelinks", languages: ["en"])
    else { return nil }
    for hit in named {
      guard let item = items[hit.id], item.ids("P31").contains("Q5") else { continue }
      let description = (hit.description ?? "").lowercased()
      let title = hit.label ?? text
      if allowed(.author), Self.writerWords.contains(where: description.contains) {
        return (CollectionOffer(kind: .author, title: title, sourceID: hit.id), item.wikipediaCount)
      }
      if allowed(.director), Self.offeredDirectorWords.contains(where: description.contains) {
        return (
          CollectionOffer(kind: .director, title: title, sourceID: hit.id), item.wikipediaCount
        )
      }
    }
    return nil
  }

  /// Offered only for a director's name: "film" alone also describes actors.
  private static let offeredDirectorWords = ["director", "filmmaker", "animator"]

  // MARK: People

  /// What a person's description says they are, per kind.
  private static let writerWords = [
    "writer", "novelist", "author", "poet", "historian", "philosopher", "journalist", "essayist",
    "playwright", "dramatist", "scientist", "professor",
  ]
  private static let directorWords = ["director", "filmmaker", "animator", "film"]

  private func person(_ name: String, described words: [String]) async throws
    -> WikidataClient.SearchHit?
  {
    let hits = try await wikidata.search(name, limit: 10)
    return hits.first { hit in
      let description = (hit.description ?? "").lowercased()
      return words.contains { description.contains($0) }
    }
  }

  private func author(_ name: String) async throws -> FoundCollection? {
    guard let hit = try await person(name, described: Self.writerWords) else { return nil }
    let title = hit.label ?? name
    async let photo = portrait(of: hit.id)
    let (slots, isComplete) = try await works.authorBooks(hit.id, name: title)
    guard !slots.isEmpty else { return nil }
    var found = FoundCollection(
      kind: .author, title: title, sourceID: SourceID.wikidata.id(hit.id), slots: slots,
      coverURL: try await photo)
    found.isComplete = isComplete
    return found
  }

  private func director(_ name: String) async throws -> FoundCollection? {
    guard let hit = try await person(name, described: Self.directorWords) else { return nil }
    async let photo = portrait(of: hit.id)
    let slots = try await works.directorFilms(hit.id)
    return slots.isEmpty
      ? nil
      : FoundCollection(
        kind: .director, title: hit.label ?? name, sourceID: SourceID.wikidata.id(hit.id),
        slots: slots, coverURL: try await photo)
  }

  // MARK: Series

  private func series(_ name: String, mediaType: MediaType) async throws -> FoundCollection? {
    guard let found = try await findSeries(name, mediaType: mediaType) else { return nil }
    let slots = try await works.seriesEntries(found.id, mediaType: mediaType)
    return slots.isEmpty
      ? nil
      : FoundCollection(
        kind: mediaType == .film ? .filmSeries : .bookSeries, title: found.title,
        sourceID: SourceID.wikidata.id(found.id), slots: slots, coverURL: Self.firstCover(slots))
  }

  /// The series item the name means: a series (not a novel, film or franchise) of that medium,
  /// its name closest to what was typed (a plural still counts as the name), the better
  /// known first.
  private func findSeries(_ name: String, mediaType: MediaType, exactly: Bool = false)
    async throws -> (id: String, title: String, wikis: Int)?
  {
    let extra = mediaType == .film ? " film series" : " novels"
    var hits: [WikidataClient.SearchHit] = []
    for text in [name, name + " series", name + extra] {
      hits += (try? await wikidata.search(text, limit: 15)) ?? []
    }
    // The name search matches labels as typed; full-text search also matches other word forms
    // ("Keepers of the Lost Cities" finds "Keeper of the Lost Cities").
    let wordForms = (try? await wikidata.search(fullText: name, limit: 5)) ?? []
    let ids = Array(Set(hits.map(\.id) + wordForms))
    let items = try await wikidata.entities(
      ids, props: "claims|labels|sitelinks|descriptions", languages: ["en", "mul"] + languages)
    let kinds = try await wikidata.englishLabels(
      Array(Set(items.values.flatMap { $0.ids("P31") })))
    let typed = TitleKey.of(name)
    let ranked = items.values.compactMap { item -> (Int, Int, String, String)? in
      let types = Set(item.ids("P31").compactMap { kinds[$0] })
      guard WikidataWorks.isSeries(types) else { return nil }
      let blob = (types.joined(separator: " ") + " " + (item.descriptions["en"] ?? "")).lowercased()
      let fits =
        mediaType == .film
        ? blob.contains("film") || blob.contains("movie")
        : ["book", "novel", "literary", "fantasy series", "young adult"].contains(
          where: blob.contains)
          && !blob.contains("film series")
      guard fits else { return nil }
      let label = item.label(in: ["en", "mul"] + languages) ?? ""
      let bare = TitleKey.of(
        label.replacing(/\s*\(.*?\)/, with: "").replacing(/(?i)\b(film )?series\b/, with: ""))
      let closeness = TitleKey.isNear(bare, typed) ? 0 : TitleKey.of(label).contains(typed) ? 1 : 2
      return (
        closeness, -item.wikipediaCount, item.id, item.label(in: languages + ["mul"]) ?? label
      )
    }.sorted { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }
    guard let best = ranked.first, best.0 < (exactly ? 1 : 2) else { return nil }
    return (best.2, best.3, -best.1)
  }

  // MARK: Shows

  /// Titles that mark a rerun of an earlier episode.
  nonisolated(unsafe) private static let rerun =
    /(?i)^\s*[\[\(]?(encore|rerun|re-run|replay|rebroadcast|best of)\b/

  /// The podcast named so; with `id`, exactly the show that was offered (two shows can share a
  /// name).
  private func podcast(_ name: String, id: String? = nil) async throws -> FoundCollection? {
    let source = ITunesPodcastSource(transport: transport)
    let typed = TitleKey.of(name)
    let shows = try await source.shows(name)
    guard
      let show = shows.first(where: { id != nil && $0.externalID == id })
        ?? shows.first(where: { TitleKey.of($0.title) == typed })
        ?? shows.first(where: { TitleKey.of($0.title).hasPrefix(typed) }) ?? shows.first
    else { return nil }
    let list = try await source.episodes(of: show)
    let own = Self.ownEpisodes(list.episodes, show: show.title)
    let slots = Self.numbered(own, complete: list.isComplete).reversed().map {
      episode, badge in
      var number: Int?
      var place: Double?
      switch badge {
      case .number(let value): number = value
      case .episode(let value): place = CollectionSlot.place(of: value)
      case nil: break
      }
      return CollectionSlot(
        id: episode.externalID ?? SourceID.podcastEpisode.id(episode.id), title: episode.title,
        mediaType: .podcastEpisode,
        year: episode.published.map { Calendar(identifier: .gregorian).component(.year, from: $0) },
        place: place, number: number, durationMinutes: episode.durationMinutes, url: episode.url,
        coverURL: episode.artworkURL ?? list.artworkURL ?? show.coverURL)
    }
    // The publisher's artwork from the feed; Apple's (the search hit's) only without it.
    return FoundCollection(
      kind: .podcast, title: show.title, sourceID: show.externalID ?? show.title, slots: slots,
      coverURL: list.artworkURL ?? show.coverURL)
  }

  /// A podcast's episodes as slots, oldest first: reruns and reposts (the same title again at
  /// about the same length, `CollectionSlot.lengthsAgree`; the newest kept) left out, then each
  /// marked. The feed's own number when it numbers its
  /// episodes once each; its season and episode ("S20 E3") when the numbers start again each
  /// season (Acquired's); otherwise its place among the episodes that aren't bonuses. A list
  /// that is only part of the show (Apple's newest 200) gets no place numbers: its oldest isn't
  /// episode 1.
  static func numbered(_ episodes: [PodcastEpisode], complete: Bool)
    -> [(episode: PodcastEpisode, badge: SlotBadge?)]
  {
    var seen: [String: [Int?]] = [:]
    let kept = episodes.filter { $0.title.firstMatch(of: rerun) == nil }.reversed()
      .filter { episode in
        let key = TitleKey.of(episode.title)
        let isRepost = (seen[key] ?? []).contains {
          CollectionSlot.lengthsAgree($0, episode.durationMinutes, mediaType: .podcastEpisode)
        }
        if !isRepost { seen[key, default: []].append(episode.durationMinutes) }
        return !isRepost
      }.reversed()
    let own = kept.compactMap(\.number)
    if !own.isEmpty, Set(own).count == own.count {
      return kept.map { ($0, $0.number.map(SlotBadge.number)) }
    }
    // Every numbered episode has a season: the feed numbers within seasons. A feed's own slip
    // (Acquired has two "S4 E3") shows as written.
    let numbered = kept.filter { $0.number != nil }
    if !numbered.isEmpty, numbered.allSatisfy({ $0.season != nil }) {
      return kept.map { episode in
        guard let season = episode.season, let number = episode.number else {
          return (episode, nil)
        }
        return (episode, .episode(EpisodePlace(season: season, episode: number)))
      }
    }
    guard complete else { return kept.map { ($0, nil) } }
    var count = 0
    return kept.map { episode in
      guard !episode.isBonus else { return (episode, nil) }
      count += 1
      return (episode, .number(count))
    }
  }

  /// Some feeds carry other shows' episodes ("METRO - …" in Serial's feed): episodes are grouped
  /// by the name before " - " or ": " (numbers ignored, so "Show 74 - …" is one group), and a
  /// group of three or more under another name than the show's leaves.
  static func ownEpisodes(_ episodes: [PodcastEpisode], show: String) -> [PodcastEpisode] {
    func prefix(_ title: String) -> String? {
      guard let range = title.range(of: " - ") ?? title.range(of: ": ") else { return nil }
      let words = TextMatch.words(TextMatch.normalised(String(title[..<range.lowerBound])))
        .filter {
          $0.allSatisfy(\.isLetter) && $0.count > 1
            && !["ep", "episode", "part", "show", "s"].contains($0)
        }
      return words.isEmpty || words.count > 4 ? nil : words.joined(separator: " ")
    }
    let showWords = Set(TextMatch.words(TextMatch.normalised(show)))
    let groups = Dictionary(grouping: episodes.compactMap { prefix($0.title) }, by: { $0 })
    let foreign = Set(
      groups.filter { name, members in
        members.count >= 3
          && Set(name.split(separator: " ").map(String.init)).isDisjoint(with: showWords)
      }.keys)
    guard !foreign.isEmpty, foreign.count < groups.count else { return episodes }
    return episodes.filter { prefix($0.title).map { !foreign.contains($0) } ?? true }
  }

  private func tvSeries(_ name: String, id: String? = nil) async throws -> FoundCollection? {
    let source = TVmazeSeriesSource(transport: transport)
    let typed = TitleKey.of(name)
    let shows = try await source.search(name).filter { $0.mediaType == .series && $0.isShow }
    guard
      let show = shows.first(where: { id != nil && $0.externalID == id })
        ?? shows.first(where: { TitleKey.of($0.title) == typed }) ?? shows.first,
      let showID = show.externalID?.split(separator: ":").last.map(String.init)
    else { return nil }
    let list = try await source.episodes(showID: showID)
    let slots = list.episodes.sorted().map { episode in
      CollectionSlot(
        id: episode.externalID
          ?? SourceID.tvmazeEpisode.id("\(episode.place.season).\(episode.place.episode)"),
        title: episode.name, mediaType: .series,
        place: CollectionSlot.place(of: episode.place),
        durationMinutes: episode.runtimeMinutes, url: episode.url,
        // The show's poster: an episode's still would give its plot away.
        coverURL: show.coverURL)
    }
    return FoundCollection(
      kind: .series, title: show.title, sourceID: show.externalID ?? show.title, slots: slots,
      coverURL: show.coverURL)
  }
}
