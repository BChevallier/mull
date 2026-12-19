import Foundation

/// A search hit from a metadata source, ready to be logged with one tap.
public struct Candidate: Identifiable, Equatable, Hashable, Sendable {
  public let title: String
  public let creator: String?
  public let mediaType: MediaType
  public let year: Int?
  public let coverURL: URL?
  public let sourceURL: URL?
  /// Stable ID at the source, prefixed with the source name (e.g. "openlibrary:/works/OL1W").
  public let externalID: String?
  /// Estimated time to take it in, for the hours bar. `nil` when unknown (e.g. YouTube).
  public let durationMinutes: Int?
  /// Books: pages, from which hours follow at the reader's speed.
  public let pageCount: Int?
  /// Articles: words, from which minutes follow at the reader's speed.
  public let wordCount: Int?
  /// Books: `true` fiction, `false` non-fiction, `nil` unknown.
  public let isFiction: Bool?
  /// Podcasts: the show's genre (Apple Podcasts).
  public let genre: String?
  /// Series: where it airs ("NBC"), which tells same-named shows apart.
  public let network: String?
  /// A podcast itself, not one of its episodes (its name is title and creator).
  public let isPodcastShow: Bool
  /// Podcast shows: how many episodes it has.
  public let episodeCount: Int?
  /// Podcast shows: the RSS feed listing every episode.
  public let feedURL: URL?
  /// Podcast shows: who presents it ("Jack Voraces").
  public let host: String?

  /// How well known the hit is, as its source measures it (Open Library readers and editions,
  /// …). Only compared with hits of the same medium from the same source; `nil` counts as
  /// least known.
  public let popularity: Double?
  /// Its other names at the source (Wikidata's labels in other languages, aliases), so a hit
  /// found by one of them isn't taken for one that matches nothing.
  public let alsoKnownAs: [String]
  /// How well known it is, 0–1 whatever the source (`Fame`): set by the search, `nil` before.
  public internal(set) var fame: Double?

  /// A whole show (a podcast or a series): picking it opens the show sheet.
  public var isShow: Bool { mediaType == .series || isPodcastShow }

  /// Which source found it: the part of its ID before ":".
  var source: SourceID? { SourceID(of: externalID) }

  var isFromAppleBooks: Bool { source == .appleBooks }

  /// Who to name next to it in search results: the creator; for a series (its own creator)
  /// the network; for a podcast show its host.
  public var byline: String? {
    if mediaType == .series { return network }
    return isPodcastShow ? host : creator
  }

  public var id: String { externalID ?? "\(mediaType.rawValue):\(title):\(creator ?? "")" }

  public init(
    title: String, creator: String?, mediaType: MediaType, year: Int?, coverURL: URL?,
    sourceURL: URL?, externalID: String?, durationMinutes: Int? = nil, pageCount: Int? = nil,
    wordCount: Int? = nil, isFiction: Bool? = nil, genre: String? = nil,
    network: String? = nil, isPodcastShow: Bool = false, episodeCount: Int? = nil,
    feedURL: URL? = nil, host: String? = nil, popularity: Double? = nil, alsoKnownAs: [String] = []
  ) {
    self.title = title
    self.creator = creator
    self.mediaType = mediaType
    self.year = year
    self.coverURL = coverURL
    self.sourceURL = sourceURL
    self.externalID = externalID
    self.durationMinutes = durationMinutes
    self.pageCount = pageCount
    self.wordCount = wordCount
    self.isFiction = isFiction
    self.genre = genre
    self.network = network
    self.isPodcastShow = isPodcastShow
    self.episodeCount = episodeCount
    self.feedURL = feedURL
    self.host = host
    self.popularity = popularity
    self.alsoKnownAs = alsoKnownAs
  }
}

/// One place to look things up (books, podcasts, …). Tested against recorded responses.
public protocol MetadataSource: Sendable {
  func search(_ text: String) async throws -> [Candidate]
  /// What it finds, so a search narrowed to one medium asks only the sources that can help.
  var media: Set<MediaType> { get }
}

extension MetadataSource {
  /// A source that doesn't say is asked whatever the medium.
  public var media: Set<MediaType> { Set(MediaType.allCases) }
}
