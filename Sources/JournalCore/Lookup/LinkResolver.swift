import Foundation

public struct LinkResult: Equatable, Sendable {
  /// Always set for a valid link: from the page when it answered, otherwise built from the link.
  public var candidate: Candidate?
  /// True when the page (or YouTube) couldn't be reached and the item was built from the link.
  public var failed: Bool
  /// A page about one episode of a series: which one, as far as the page says.
  public var episode: PageEpisode? = nil
}

/// What an episode's page says about it: its title and, when the page states it, its season
/// and number. The candidate is its show.
public struct PageEpisode: Equatable, Sendable {
  public var title: String?
  public var place: EpisodePlace?
}

/// Turns a pasted or shared link into an item: YouTube via oEmbed (no API key), anything else
/// via the page's Open Graph tags or `<title>`, with a fallback built from the link itself.
public struct LinkResolver: Sendable {
  private let transport: any HTTPTransport
  /// Podcast show links (Apple Podcasts, Spotify) resolve to the show. Safari logs single
  /// pages, so it reads those pages as before.
  var resolvesShows = true

  public init(transport: any HTTPTransport = URLSessionTransport()) {
    self.transport = transport
  }

  /// The same resolver, reading podcast show pages as plain pages.
  public var ignoringShows: LinkResolver {
    var copy = self
    copy.resolvesShows = false
    return copy
  }

  public func resolve(_ text: String) async -> LinkResult {
    guard let url = Self.url(from: text) else { return LinkResult(candidate: nil, failed: false) }
    if let videoID = Self.youTubeVideoID(in: url) {
      return await resolveYouTube(videoID)
    }
    if resolvesShows, let id = Self.applePodcastShowID(in: url),
      let show = try? await ITunesPodcastSource(transport: transport).show(id: id)
    {
      return LinkResult(candidate: show, failed: false)
    }
    if resolvesShows, Self.isSpotifyShow(url), let show = await resolveSpotifyShow(url) {
      return LinkResult(candidate: show, failed: false)
    }
    return await resolvePage(url)
  }

  // MARK: Podcast show links

  /// "podcasts.apple.com/us/podcast/<slug>/id1465181848" without an episode (`?i=`) → its ID.
  static func applePodcastShowID(in url: URL) -> String? {
    guard url.host()?.lowercased() == "podcasts.apple.com",
      URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
        .contains(where: { $0.name == "i" }) != true,
      let last = url.pathComponents.last, last.hasPrefix("id")
    else { return nil }
    let id = String(last.dropFirst(2))
    return !id.isEmpty && id.allSatisfy(\.isNumber) ? id : nil
  }

  /// "open.spotify.com/show/<id>" (episodes are "/episode/<id>").
  static func isSpotifyShow(_ url: URL) -> Bool {
    let parts = url.pathComponents.filter { $0 != "/" }
    return url.host()?.lowercased() == "open.spotify.com" && parts.count >= 2
      && parts[parts.count - 2] == "show"
  }

  /// Spotify has no keyless API: its page names the show, and Apple's directory, searched by
  /// that name, gives the cover, feed and episodes. With no match the show keeps its name.
  private func resolveSpotifyShow(_ url: URL) async -> Candidate? {
    guard let page = try? await transport.data(from: url) else { return nil }
    let meta = Self.metadata(in: String(decoding: page.prefix(2_000_000), as: UTF8.self))
    guard let name = meta.tags["og:title"].map(Self.clean), !name.isEmpty else { return nil }
    let shows = (try? await ITunesPodcastSource(transport: transport).shows(name)) ?? []
    if let match = shows.first(where: { Lookup.matchRank($0.title, name) == 0 }) { return match }
    return Candidate(
      title: name, creator: name, mediaType: .podcastEpisode, year: nil,
      coverURL: meta.tags["og:image"].flatMap(URL.init(string:)), sourceURL: url,
      externalID: SourceID.link.id(url.absoluteString), isPodcastShow: true)
  }

  // MARK: Recognising links

  /// A URL if the text is a single link ("https://…", "www.…", "youtube.com/watch?v=…"),
  /// otherwise `nil`, so ordinary text is searched instead.
  public static func url(from text: String) -> URL? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
    let lowered = trimmed.lowercased()
    let candidate: String
    if lowered.hasPrefix("http://") || lowered.hasPrefix("https://") {
      candidate = trimmed
    } else if lowered.hasPrefix("www.") || (trimmed.contains("/") && trimmed.contains(".")) {
      candidate = "https://" + trimmed
    } else {
      return nil
    }
    guard let url = URL(string: candidate), let host = url.host(), host.contains("."),
      let tld = host.split(separator: ".").last, tld.count >= 2, tld.allSatisfy(\.isLetter)
    else { return nil }
    return url
  }

  static func youTubeVideoID(in url: URL) -> String? {
    guard let host = url.host()?.lowercased() else { return nil }
    let parts = url.pathComponents.filter { $0 != "/" }
    var id: String?
    if host == "youtu.be" {
      id = parts.first
    } else if host == "youtube.com" || host.hasSuffix(".youtube.com") {
      if parts.first == "watch" {
        id =
          URLComponents(url: url, resolvingAgainstBaseURL: false)?
          .queryItems?.first { $0.name == "v" }?.value
      } else if let first = parts.first, ["shorts", "embed", "live", "v"].contains(first),
        parts.count > 1
      {
        id = parts[1]
      }
    }
    guard let id, id.count == 11,
      id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    else { return nil }
    return id
  }

  // MARK: YouTube

  private func resolveYouTube(_ videoID: String) async -> LinkResult {
    let watchURL = URL(string: "https://www.youtube.com/watch?v=\(videoID)")!
    var components = URLComponents(string: "https://www.youtube.com/oembed")!
    components.queryItems = [
      URLQueryItem(name: "url", value: watchURL.absoluteString),
      URLQueryItem(name: "format", value: "json"),
    ]
    struct OEmbed: Decodable {
      let title: String?
      let authorName: String?
      let thumbnailURL: String?

      enum CodingKeys: String, CodingKey {
        case title
        case authorName = "author_name"
        case thumbnailURL = "thumbnail_url"
      }
    }
    let embed = try? JSONDecoder().decode(
      OEmbed.self, from: await transport.data(from: components.url!))
    let title = embed?.title.map(Self.clean).flatMap { $0.isEmpty ? nil : $0 }
    return LinkResult(
      candidate: Candidate(
        title: title ?? "youtu.be/\(videoID)",
        creator: embed?.authorName,
        mediaType: .video,
        year: nil,
        coverURL: embed?.thumbnailURL.flatMap(URL.init(string:))
          ?? URL(string: "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg"),
        sourceURL: watchURL,
        externalID: SourceID.youtube.id(videoID)),
      failed: title == nil)
  }

  // MARK: Web pages

  private static let podcastHosts = [
    "podcasts.apple.com", "open.spotify.com", "overcast.fm", "pca.st", "pocketcasts.com",
  ]

  /// An Apple TV film or series page ("tv.apple.com/us/show/severance/umc.cmc.…"): its type
  /// and the slug, which names it when the page can't be read.
  static func appleTVPage(_ url: URL) -> (type: MediaType, slug: String)? {
    guard url.host()?.lowercased() == "tv.apple.com" else { return nil }
    let parts = url.pathComponents.filter { $0 != "/" }
    for (index, part) in parts.enumerated() where index + 1 < parts.count {
      if part == "movie" { return (.film, parts[index + 1]) }
      if part == "show" { return (.series, parts[index + 1]) }
    }
    return nil
  }

  /// "Watch Severance - Show - Apple TV" → "Severance".
  static func appleTVTitle(_ text: String) -> String {
    var title = clean(text.replacingOccurrences(of: "\u{200E}", with: ""))
    if title.hasPrefix("Watch ") { title.removeFirst("Watch ".count) }
    for suffix in [" - Show - Apple TV", " - Movie - Apple TV", " - Apple TV+", " - Apple TV"]
    where title.hasSuffix(suffix) {
      title.removeLast(suffix.count)
      break
    }
    return title
  }

  private func resolvePage(_ url: URL) async -> LinkResult {
    let host = (url.host() ?? "").lowercased()
    let siteHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    let page = try? await transport.data(from: url)
    let html = page.map { String(decoding: $0.prefix(2_000_000), as: UTF8.self) }
    let meta = html.map { Self.metadata(in: $0) }

    let pageType = meta?.tags["og:type"]?.lowercased() ?? ""
    var mediaType: MediaType = .article
    if Self.podcastHosts.contains(where: { siteHost == $0 || siteHost.hasSuffix("." + $0) }) {
      mediaType = .podcastEpisode
    } else if let typed = Self.mediaType(ofPageType: pageType) {
      mediaType = typed
    }

    let rawTitle = meta.flatMap { $0.tags["og:title"] ?? $0.tags["twitter:title"] ?? $0.title }
    let siteName = meta?.tags["og:site_name"]
    let (title, suffix) = Self.splitSiteSuffix(
      rawTitle.map(Self.clean) ?? "", siteName: siteName, host: siteHost)
    let image = (meta?.tags["og:image"] ?? meta?.tags["twitter:image"])
      .flatMap { URL(string: $0, relativeTo: url)?.absoluteURL }
      // Web images only: the page could name a file on this device or another scheme.
      .flatMap { $0.isOnTheWeb ? $0 : nil }

    var link = URLComponents(url: url, resolvingAgainstBaseURL: false)
    link?.fragment = nil
    if let appleTV = Self.appleTVPage(url) {
      let named = rawTitle.map(Self.appleTVTitle) ?? ""
      let title =
        named.isEmpty
        ? (appleTV.slug.replacingOccurrences(of: "-", with: " ").capitalized) : named
      return LinkResult(
        candidate: Candidate(
          title: title,
          creator: appleTV.type == .series ? title : nil,  // the page doesn't name a director
          mediaType: appleTV.type, year: nil, coverURL: image, sourceURL: url,
          externalID: SourceID.link.id(link?.url?.absoluteString ?? url.absoluteString)),
        failed: page == nil)
    }
    let fallbackTitle = Self.titleFromPath(url) ?? siteHost
    if [.film, .series, .book].contains(mediaType), let meta, !title.isEmpty {
      let named = Self.typedPage(
        mediaType, title: title, pageType: pageType, meta: meta, siteName: siteName,
        host: siteHost)
      return LinkResult(
        candidate: Candidate(
          title: named.title, creator: named.creator, mediaType: mediaType, year: named.year,
          coverURL: image, sourceURL: url,
          externalID: SourceID.link.id(link?.url?.absoluteString ?? url.absoluteString)),
        failed: false,
        episode: pageType == "video.episode" ? Self.episode(title: title, meta: meta) : nil)
    }
    return LinkResult(
      candidate: Candidate(
        title: title.isEmpty ? fallbackTitle : title,
        creator: (mediaType == .podcastEpisode
          ? Self.showName(inTitleTag: meta?.title, episode: title, site: siteName) : nil)
          ?? siteName.map(Self.clean) ?? suffix ?? siteHost,
        mediaType: mediaType,
        year: nil,
        coverURL: image,
        sourceURL: url,
        externalID: SourceID.link.id(link?.url?.absoluteString ?? url.absoluteString),
        wordCount: mediaType == .article ? html.flatMap(Self.wordCount) : nil),
      failed: page == nil)
  }

  /// What a page's Open Graph type says it is. Other types ("article", "website", "profile",
  /// "books.author", …) say nothing about a medium: `nil`, so the page stays an article.
  static func mediaType(ofPageType type: String) -> MediaType? {
    switch type {
    case "video.movie": .film
    case "video.tv_show", "video.episode": .series
    case "book", "books.book": .book
    default: type.hasPrefix("video") ? .video : nil
    }
  }

  /// A film, series or book page's title, creator and year. The site never made the work, so
  /// it is never the creator: a film takes the director when the page names one ("Directed
  /// by" in its Twitter card, as on Letterboxd), a book the author its `<title>` names
  /// ("<book> by <author> | Goodreads"), a series its own name (the show is its own creator).
  static func typedPage(
    _ type: MediaType, title: String, pageType: String, meta: PageMetadata, siteName: String?,
    host: String
  ) -> (title: String, creator: String?, year: Int?) {
    switch type {
    case .film:
      let named = screenTitle(title, isEpisode: false)
      return (named.title, director(in: meta), named.year)
    case .series:
      let named = screenTitle(title, isEpisode: pageType == "video.episode")
      return (named.title, named.title, named.year)
    default:
      return (title, author(inTitleTag: meta.title, book: title, site: siteName, host: host), nil)
    }
  }

  /// "12 Angry Men (1957) ⭐ 9.0 | Crime, Drama" (IMDb) → ("12 Angry Men", 1957);
  /// "Breaking Bad (TV Series 2008–2013)" → ("Breaking Bad", 2008). An episode page
  /// (`"Breaking Bad" Pilot (TV Episode 2008)`) gives its show, which is what gets logged
  /// as a series; an episode title without a quoted show is kept whole.
  static func screenTitle(_ title: String, isEpisode: Bool) -> (title: String, year: Int?) {
    var text = title
    if let rating = text.range(of: " ⭐") { text = String(text[..<rating.lowerBound]) }
    text = text.trimmingCharacters(in: .whitespaces)
    if isEpisode, let show = text.firstMatch(of: /^"([^"]+)"\s/)?.output.1 {
      return (String(show), nil)
    }
    guard let match = text.firstMatch(of: /^(.*\S)\s*\(([^()]*)\)$/),
      let year = match.output.2.firstMatch(of: /\b(1[89]\d\d|2\d\d\d)\b/)
    else { return (text, nil) }
    return (String(match.output.1), Int(year.output.1))
  }

  /// `"Breaking Bad" Pilot (TV Episode 2008) ⭐ 9.0 | Crime` → "Pilot"; the place from a
  /// description that states it ("S1.E1 ∙ …", as IMDb shows it). `nil` when the page names
  /// neither.
  static func episode(title: String, meta: PageMetadata) -> PageEpisode? {
    var text = title
    if let rating = text.range(of: " ⭐") { text = String(text[..<rating.lowerBound]) }
    var name: String?
    if let match = text.firstMatch(of: /^"[^"]+"\s+(.*\S)/) {
      name = String(match.output.1)
        .replacing(/\s*\([^()]*\)$/, with: "")
        .trimmingCharacters(in: .whitespaces)
    }
    let place = ["og:description", "twitter:description", "description"]
      .lazy.compactMap { meta.tags[$0]?.firstMatch(of: /\bS(\d{1,3})\.E(\d{1,4})\b/) }
      .first.flatMap { match in
        Int(match.output.1).flatMap { season in
          Int(match.output.2).map { EpisodePlace(season: season, episode: $0) }
        }
      }
    if name?.isEmpty == true { name = nil }
    guard name != nil || place != nil else { return nil }
    return PageEpisode(title: name, place: place)
  }

  /// The director a Twitter card names ("twitter:label1" "Directed by", "twitter:data1").
  static func director(in meta: PageMetadata) -> String? {
    for index in 1...4 where meta.tags["twitter:label\(index)"]?.lowercased() == "directed by" {
      if let name = meta.tags["twitter:data\(index)"].map(clean), !name.isEmpty { return name }
    }
    return nil
  }

  /// "Mistborn (Mistborn, #1) by Brandon Sanderson | Goodreads" → "Brandon Sanderson".
  static func author(inTitleTag titleTag: String?, book: String, site: String?, host: String)
    -> String?
  {
    guard let titleTag else { return nil }
    let (text, _) = splitSiteSuffix(clean(titleTag), siteName: site, host: host)
    let prefix = book + " by "
    guard text.lowercased().hasPrefix(prefix.lowercased()) else { return nil }
    let name = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? nil : name
  }

  struct PageMetadata {
    var tags: [String: String] = [:]
    var title: String?
  }

  /// Reads `<meta property|name=… content=…>` (any attribute order) and `<title>`.
  static func metadata(in html: String) -> PageMetadata {
    var result = PageMetadata()
    let head =
      html.range(of: "</head>", options: .caseInsensitive).map { html[..<$0.lowerBound] }
      ?? html[...]
    let attribute = /([a-zA-Z:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/
    for tag in head.matches(of: /<meta\s[^>]*>/.ignoresCase()) {
      var attributes: [String: String] = [:]
      for match in tag.output.matches(of: attribute) {
        attributes[match.output.1.lowercased()] = String(match.output.2 ?? match.output.3 ?? "")
      }
      if let key = (attributes["property"] ?? attributes["name"])?.lowercased(),
        let content = attributes["content"], result.tags[key] == nil
      {
        result.tags[key] = decodeEntities(content)
      }
    }
    if let match = head.firstMatch(of: /<title[^>]*>([\s\S]*?)<\/title>/.ignoresCase()) {
      result.title = decodeEntities(String(match.output.1))
    }
    return result
  }

  /// "Chess Story - Wikipedia" → ("Chess Story", "Wikipedia") when the suffix is the site.
  static func splitSiteSuffix(_ title: String, siteName: String?, host: String) -> (String, String?)
  {
    let hostLabel = host.split(separator: ".").dropLast().last.map(String.init) ?? host
    for separator in [" - ", " | ", " — ", " – ", " · "] {
      guard let range = title.range(of: separator, options: .backwards) else { continue }
      let suffix = String(title[range.upperBound...]).trimmingCharacters(in: .whitespaces)
      let key = suffix.lowercased()
      if key == siteName?.lowercased() || key.replacingOccurrences(of: " ", with: "") == hostLabel {
        return (String(title[..<range.lowerBound]).trimmingCharacters(in: .whitespaces), suffix)
      }
    }
    return (title, nil)
  }

  /// The words in `<body>` (reading time follows at the reader's speed); `nil` for very short
  /// pages.
  static func wordCount(in html: String) -> Int? {
    guard let body = html.range(of: "<body", options: .caseInsensitive) else { return nil }
    let text = html[body.lowerBound...]
      .replacing(/<(script|style)[\s\S]*?<\/\1>/.ignoresCase(), with: " ")
      .replacing(/<[^>]+>/, with: " ")
    let words = text.split(whereSeparator: \.isWhitespace).count
    guard words >= 200 else { return nil }
    return words
  }

  /// Podcast sites title episode pages "<episode> - <show> - <site>"; the show is the creator.
  static func showName(inTitleTag titleTag: String?, episode: String, site: String?) -> String? {
    guard let titleTag else { return nil }
    let parts = clean(titleTag).components(separatedBy: " - ")
      .map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count >= 3, parts.first?.lowercased() == episode.lowercased() else { return nil }
    if let site, parts.last?.lowercased() != site.lowercased() { return nil }
    let show = parts[parts.count - 2]
    return show.isEmpty ? nil : show
  }

  /// "/essays/how-to-think-clearly.html" → "How to think clearly".
  static func titleFromPath(_ url: URL) -> String? {
    guard let last = url.pathComponents.last(where: { $0 != "/" }) else { return nil }
    let words = (last as NSString).deletingPathExtension
      .replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
      .trimmingCharacters(in: .whitespaces)
    guard let first = words.first else { return nil }
    return first.uppercased() + words.dropFirst()
  }

  static func clean(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  static func decodeEntities(_ text: String) -> String {
    guard text.contains("&") else { return text }
    var result = text
    for (entity, character) in [
      ("&quot;", "\""), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "),
    ] {
      result = result.replacingOccurrences(of: entity, with: character)
    }
    result = result.replacing(/&#(x[0-9a-fA-F]+|[0-9]+);/) { match in
      let value = String(match.output.1)
      let scalar =
        value.hasPrefix("x") ? UInt32(value.dropFirst(), radix: 16) : UInt32(value, radix: 10)
      return scalar.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
    }
    return result.replacingOccurrences(of: "&amp;", with: "&")
  }
}
