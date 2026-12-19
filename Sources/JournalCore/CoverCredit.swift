import Foundation

/// Whose cover an entry shows, and the page to link next to it. Apple allows iTunes artwork
/// only to promote the store item, next to a link to it; TVmaze (CC BY-SA) and Open Library ask
/// for a link back; a Wikimedia Commons file (CC BY or BY-SA) is credited by a link to its page,
/// which names its author and licence.
public struct CoverCredit: Equatable, Hashable, Sendable {
  public enum Source: Sendable {
    case appleTV, applePodcasts, appleBooks, tvmaze, wikimediaCommons, openLibrary, youtube
  }

  public let source: Source
  /// `nil` while the store page isn't known yet (the next lookup pass looks for it).
  public let url: URL?

  public init(source: Source, url: URL?) {
    self.source = source
    self.url = url
  }
}

extension CoverCredit {
  /// The credit a picture asks for, wherever it shows (a slot, a collection's cover, a voice):
  /// Commons, Open Library, TVmaze or YouTube, linking to `page` when it is on that site. `nil`
  /// for any other picture (Apple's is credited on entries only, by their store page; a
  /// podcast's artwork from its own feed, which the publisher offers to every podcast app, and
  /// own pictures need none).
  public static func forPicture(_ url: URL?, page: URL? = nil) -> CoverCredit? {
    guard let url, let host = url.host() else { return nil }
    if host.hasSuffix("wikimedia.org") {
      return commonsPage(of: url).map { CoverCredit(source: .wikimediaCommons, url: $0) }
    }
    if host.hasSuffix("openlibrary.org") {
      let own = page.flatMap { $0.host()?.hasSuffix("openlibrary.org") == true ? $0 : nil }
      return CoverCredit(source: .openLibrary, url: own ?? openLibraryPage(of: url))
    }
    if host.hasSuffix("ytimg.com") {
      // YouTube asks that it be clear it is the source: the video's page, else YouTube.
      let video = page.flatMap { page in
        ["youtube.com", "youtu.be"].contains { page.host()?.hasSuffix($0) == true } ? page : nil
      }
      return CoverCredit(source: .youtube, url: video ?? URL(string: "https://www.youtube.com"))
    }
    if host.hasSuffix("tvmaze.com") {
      let own = page.flatMap { $0.host()?.hasSuffix("tvmaze.com") == true ? $0 : nil }
      return CoverCredit(source: .tvmaze, url: own ?? URL(string: "https://www.tvmaze.com"))
    }
    return nil
  }

  /// Apple's artwork, credited by its store item's page: the first of `pages` on apple.com,
  /// or no link (plain text) while none is known. `nil` for any other picture, and for a medium
  /// Apple doesn't sell.
  static func forApplePicture(
    _ url: URL?, mediaType: MediaType?, pages: [URL?]
  ) -> CoverCredit? {
    guard let host = url?.host(), host.hasSuffix("mzstatic.com") else { return nil }
    let source: Source
    switch mediaType {
    case .film, .series: source = .appleTV
    case .podcastEpisode: source = .applePodcasts
    case .book: source = .appleBooks
    case .video, .article, nil: return nil
    }
    let store = pages.lazy.compactMap { $0 }.first { $0.host()?.hasSuffix("apple.com") == true }
    return CoverCredit(source: source, url: store)
  }

  /// A Commons file's page from its address: "…/Special:FilePath/<name>" or an upload address
  /// ("…/commons/a/ab/<name>", or a thumbnail "…/commons/thumb/a/ab/<name>/600px-<name>").
  private static func commonsPage(of url: URL) -> URL? {
    let parts = url.pathComponents
    let name: String?
    if let index = parts.firstIndex(of: "Special:FilePath"), index + 1 < parts.count {
      name = parts[index + 1]
    } else if let index = parts.firstIndex(of: "thumb"), index + 3 < parts.count {
      name = parts[index + 3]
    } else if parts.contains("commons") {
      name = parts.last
    } else {
      name = nil
    }
    guard let name, !name.isEmpty else { return nil }
    var components = URLComponents(string: "https://commons.wikimedia.org/wiki/")!
    components.path += "File:" + name
    return components.url
  }

  /// A cover by edition ID ("/b/olid/OL7M-L.jpg") links to that book; any other to Open Library.
  private static func openLibraryPage(of cover: URL) -> URL? {
    let parts = cover.pathComponents
    if parts.count == 4, parts[1] == "b", parts[2] == "olid",
      let edition = parts[3].split(separator: "-").first
    {
      return URL(string: "https://openlibrary.org/books/\(edition)")
    }
    return URL(string: "https://openlibrary.org")
  }
}

extension ItemRecord {
  /// The credit for the cover shown: a chosen one's, else its own.
  var coverCredit: CoverCredit? {
    guard let shown = coverURL, let cover = shown.host() else { return nil }
    let pages = [coverPageURLString, sourceURLString].compactMap { $0.flatMap(URL.init(string:)) }
    if cover.hasSuffix("mzstatic.com") {
      return CoverCredit.forApplePicture(
        shown, mediaType: mediaTypeRaw.flatMap(MediaType.init(rawValue:)), pages: pages)
    }
    // The entry's own page first (an episode's), else the show's: one link, the most specific,
    // instead of a credit to the show beside a link to the episode.
    for page in pages.reversed() {
      if let credit = CoverCredit.forPicture(shown, page: page), credit.url == page {
        return credit
      }
    }
    return CoverCredit.forPicture(shown)
  }

  /// An Apple cover whose store page isn't known: the next lookup pass finds it.
  var needsStorePageForCover: Bool {
    guard let credit = coverCredit, credit.url == nil else { return false }
    return [.appleTV, .applePodcasts, .appleBooks].contains(credit.source)
  }
}
