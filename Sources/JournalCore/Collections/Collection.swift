import Foundation

/// What a collection gathers. The engine builds every kind but
/// `list`, which is filled by hand ("Want to").
public enum CollectionKind: String, Sendable, Codable, CaseIterable {
  case podcast
  case series
  case author
  case director
  case bookSeries
  case filmSeries
  /// Made by hand, any media mixed: "Want to".
  case list

  /// The medium of its slots; `nil` for a list, whose slots each have their own.
  public var mediaType: MediaType? {
    switch self {
    case .podcast: .podcastEpisode
    case .series: .series
    case .author, .bookSeries: .book
    case .director, .filmSeries: .film
    case .list: nil
    }
  }

  /// Its slots are all by one creator, the collection's name: a show's episodes, an author's
  /// books. A series of books or films has none of its own.
  public var hasOneCreator: Bool {
    switch self {
    case .podcast, .series, .author, .director: true
    case .bookSeries, .filmSeries, .list: false
    }
  }
}

/// One place in a collection: grey until something logged matches it.
public struct CollectionSlot: Equatable, Hashable, Sendable, Identifiable {
  /// The source's ID ("wikidata:Q3335", "tvmaze-episode:12", a podcast episode's guid…).
  public let id: String
  /// In the app's language where the source has it.
  public var title: String
  /// The same work's other titles (original language, translations, aliases), for matching.
  public var otherTitles: [String]
  public var mediaType: MediaType
  public var year: Int?
  /// Where it sits: a series number, "season.episode", or nil when the order is by date.
  public var place: Double?
  /// A podcast episode's number ("#212").
  public var number: Int?
  public var durationMinutes: Int?
  public var url: URL?
  /// Its cover: the episode's artwork, the show's poster, the book's or film's cover.
  public var coverURL: URL?

  public init(
    id: String, title: String, otherTitles: [String] = [], mediaType: MediaType, year: Int? = nil,
    place: Double? = nil, number: Int? = nil, durationMinutes: Int? = nil, url: URL? = nil,
    coverURL: URL? = nil
  ) {
    self.number = number
    self.coverURL = coverURL
    self.id = id
    self.title = title
    self.otherTitles = otherTitles
    self.mediaType = mediaType
    self.year = year
    self.place = place
    self.durationMinutes = durationMinutes
    self.url = url
  }

  /// A TV episode's place as a slot keeps it: season × 1000 + episode.
  public static func place(of episode: EpisodePlace) -> Double {
    Double(episode.season) * 1000 + Double(episode.episode)
  }

  /// The TV episode a slot's place stands for.
  public static func episode(at place: Double) -> EpisodePlace {
    EpisodePlace(season: Int(place) / 1000, episode: Int(place) % 1000)
  }

  /// Every title the slot answers to.
  public var titles: [String] { [title] + otherTitles }

  /// Whether two things with the same title can be the same one, by their lengths in minutes.
  /// A podcast's title can recur ("Mailbag" every week): at about the same length (within
  /// `repostMinutes`, or a length unknown) it's a repost of the same episode, otherwise
  /// another episode. Other media go by title alone: their lengths come from different
  /// sources and can differ for the same film.
  static func lengthsAgree(_ one: Int?, _ other: Int?, mediaType: MediaType?) -> Bool {
    guard mediaType == .podcastEpisode, let one, let other else { return true }
    return abs(one - other) <= repostMinutes
  }

  static let repostMinutes = 2
}

/// A collection as the engine found it: its kind, name and every slot in order.
public struct FoundCollection: Equatable, Sendable {
  public let kind: CollectionKind
  public let title: String
  /// The source ID of what was collected ("wikidata:Q3335", "itunes-show:…", "tvmaze:169").
  public let sourceID: String
  public var slots: [CollectionSlot]
  /// Its own cover: a podcast's artwork, a TV show's poster, a writer's or director's photo, a
  /// series' first book or film. `nil` when there's none (a plain square).
  public var coverURL: URL?
  /// Every source answered. Built while one couldn't be reached (Open Library down), it may
  /// lack titles or keep ones a full answer leaves out: a refresh then keeps what it has and
  /// tries again later.
  public var isComplete = true

  public init(
    kind: CollectionKind, title: String, sourceID: String, slots: [CollectionSlot],
    coverURL: URL? = nil
  ) {
    self.kind = kind
    self.title = title
    self.sourceID = sourceID
    self.slots = slots
    self.coverURL = coverURL
  }
}

/// "Collect Haruki Murakami's books": what the add field offers for a typed name, before anything
/// is fetched. Collecting it builds the collection (`CollectionEngine.collect(_:)`).
public struct CollectionOffer: Equatable, Hashable, Sendable {
  public let kind: CollectionKind
  public let title: String
  /// The Wikidata item of a person or series ("Q134798"); a show's ID among the search hits.
  public let sourceID: String

  public init(kind: CollectionKind, title: String, sourceID: String) {
    self.kind = kind
    self.title = title
    self.sourceID = sourceID
  }

  /// A show hit (a podcast or a TV series) offered as every episode of it; `nil` for anything
  /// else.
  public init?(show hit: Candidate) {
    guard hit.isShow else { return nil }
    self.init(
      kind: hit.isPodcastShow ? .podcast : .series, title: hit.title,
      sourceID: hit.externalID ?? hit.title)
  }

  /// The source ID the collection it builds is kept under.
  public var collectionSourceID: String {
    switch kind {
    case .author, .director, .bookSeries, .filmSeries: SourceID.wikidata.id(sourceID)
    case .podcast, .series, .list: sourceID
    }
  }
}
