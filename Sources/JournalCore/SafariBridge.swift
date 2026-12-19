import Foundation
import SwiftData

/// The Safari popover's only way into the journal. Its JavaScript sends one JSON request per
/// action and gets one JSON reply; the extension's Swift handler just passes the bytes through.
///
/// Requests (`action`):
/// - `page` {url, title?, draft?}: the page as it would be logged, its entry if it's already in
///   the journal, and the reflection to show (the entry's, or the media type's empty fields).
///   For an entry, `base` identifies its reflection: the popover keeps it with a draft.
///   `draft` {mediaType?, base?} is the draft the popover kept for this page: `keepsDraft`
///   says whether to use it (not when the entry has changed since its `base`), and a new
///   page comes back as the draft's type. Looking never logs anything.
/// - `save` {url, page?, itemID?, reflection}: logs the page (or updates its entry) with the
///   reflection, as the page's `mediaType`; `base` is the saved reflection's. A page's
///   episode counts only while its type is Series. `itemID` never points the save at another
///   entry, or at a deleted one (`entry(ofPage:page:sent:)`).
/// - `template` {mediaType, page?, reflection}: the type was changed before saving; that type's
///   fields, keeping what was typed in `reflection` (`Reflection.moved(onto:)`), and `page` as
///   that type. Series gets the episode template without looking up a next episode: a page
///   that wasn't offered as an episode is saved as a Series entry without one.
/// - `show` {reflection, add?}: the reflection as typed, shown again, after adding a field of
///   kind `add` where it belongs (`added` is its id).
/// - `known` {url}: whether the page is in the journal, for the toolbar badge.
/// - `open` {itemID}: the link that opens the entry in the app.
///
/// Every reflection sent to the popover says how to show each field (`ShownReflection`), and
/// every page how to show its type: `types` (the menu, in order), `typeEditable` (only before
/// it's logged) and `showsPlace` (season and episode, only for an offered episode still a
/// Series). So the popover decides nothing: it renders what it's sent and sends back what was
/// typed or picked. A `mediaType` mull doesn't know is refused.
///
/// Every reply carries `lang`, the language chosen in the app (`PopoverLanguage`): the popover
/// shows its own texts and the placeholders' message keys in it. No `lang` means "System": the
/// popover follows the Mac's language.
@MainActor
public struct SafariBridge {
  private let journal: Journal
  private let links: LinkResolver
  /// Finds the show behind a series or episode page, and its episodes.
  private let series: TVmazeSeriesSource
  /// The app's language code for the popover, `nil` to follow the Mac's.
  private let language: String?

  public init(
    journal: Journal, links: LinkResolver = LinkResolver(),
    series: TVmazeSeriesSource = TVmazeSeriesSource(), language: String? = nil
  ) {
    self.journal = journal
    self.links = links.ignoringShows
    self.series = series
    self.language = language
  }

  /// A page as the popover shows it and sends back on save.
  public struct Page: Codable, Equatable, Sendable {
    public var title: String
    public var creator: String?
    public var mediaType: MediaType
    public var coverURL: String?
    public var sourceURL: String?
    public var externalID: String?
    public var durationMinutes: Int?
    public var wordCount: Int?
    /// Series episodes: which show and which episode (editable in the popover). `showID` is
    /// TVmaze's, when the show was found there.
    public var show: String?
    public var showID: String?
    public var season: Int?
    public var episode: Int?
  }

  struct ItemRef: Codable {
    var id: UUID
    var loggedAt: Date
  }

  struct Request: Decodable {
    var action: String
    var url: String?
    var title: String?
    var itemID: UUID?
    var page: Page?
    var reflection: Reflection?
    var add: FieldKind?
    var mediaType: MediaType?
    var draft: Draft?
  }

  /// What the popover keeps of a page's draft that the bridge decides on.
  struct Draft: Decodable {
    /// A type mull no longer knows is ignored rather than refused, so an old draft can't lock
    /// the page.
    var mediaType: String?
    var base: String?
  }

  struct Reply: Encodable {
    var page: Page?
    var item: ItemRef?
    var reflection: ShownReflection?
    /// The entry's saved reflection, as `Reflection.fingerprint`.
    var base: String?
    var added: UUID?
    var known: Bool?
    var open: String?
    var error: String?
    var lang: String?
    var types: [MediaType]?
    var typeEditable: Bool?
    var showsPlace: Bool?
    /// Whether the draft sent with `page` is still good to use.
    var keepsDraft: Bool?
  }

  /// The types a page can be logged as, in the popover menu's order.
  static let types: [MediaType] = [.article, .video, .podcastEpisode, .book, .film, .series]

  /// Season and episode show for a page offered as an episode while it's still a Series, and
  /// only before it's logged.
  private static func showsPlace(_ page: Page, logged: Bool) -> Bool {
    !logged && page.mediaType == .series && page.season != nil
  }

  /// The reply when the journal can't be opened, in the same shape as the bridge's own: it says
  /// the language too, so the popover's error reads in the app's language.
  public static func journalUnavailable(language: String?) -> Data {
    encode(Reply(error: "journal", lang: language))
  }

  private static func encode(_ reply: Reply) -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    return (try? encoder.encode(reply)) ?? Data(#"{"error":"encoding"}"#.utf8)
  }

  public func handle(_ data: Data) async -> Data {
    var reply: Reply
    do {
      reply = try await answer(JSONDecoder().decode(Request.self, from: data))
    } catch {
      reply = Reply(error: String(describing: error))
    }
    reply.lang = language
    return Self.encode(reply)
  }

  private func answer(_ request: Request) async throws -> Reply {
    switch request.action {
    case "page":
      let url = try pageURL(request)
      var reply: Reply
      if let item = try journal.item(atPage: url) {
        let saved = try journal.savedReflection(for: item.id)
        reply = Reply(
          page: Page(item), item: ItemRef(id: item.id, loggedAt: item.loggedAt),
          reflection: ShownReflection(saved), base: saved.fingerprint)
      } else {
        let resolved = await resolveNamingEpisode(url, tabTitle: request.title)
        var page = resolved.page
        if page.mediaType == .series {
          // An episode's page offers that episode, a show's page its next one.
          page = await episodePage(
            ofShow: page.title, cover: page.coverURL, episode: resolved.episode)
        }
        reply = Reply(page: page, reflection: ShownReflection(try template(for: page.mediaType)))
      }
      let logged = reply.item != nil
      if let draft = request.draft {
        let keeps = draft.base == reply.base
        reply.keepsDraft = keeps
        // A new page's type can be changed, so a kept draft brings back the type it was left at.
        if keeps, !logged, let type = draft.mediaType.flatMap(MediaType.init(rawValue:)) {
          reply.page?.mediaType = type
        }
      }
      reply.types = Self.types
      reply.typeEditable = !logged
      reply.showsPlace = reply.page.map { Self.showsPlace($0, logged: logged) } ?? false
      return reply
    case "save":
      let url = try pageURL(request)
      guard let reflection = request.reflection else { throw BridgeError.missing("reflection") }
      let id: UUID
      if let entry = try entry(ofPage: url, page: request.page, sent: request.itemID) {
        id = entry
      } else {
        let page: Page
        if let sent = request.page {
          page = sent
        } else {
          page = await resolve(url, tabTitle: request.title)
        }
        if page.mediaType == .series, let show = page.show,
          let season = page.season, let episode = page.episode
        {
          id = try await logEpisode(
            of: show, place: EpisodePlace(season: season, episode: episode), page: page)
        } else {
          id = try journal.logItem(page.candidate(fallbackURL: url)).id
        }
      }
      try journal.saveReflection(reflection, for: id)
      let item = try journal.items().first { $0.id == id }
      // Now an entry: its type is changed in the app.
      return Reply(
        item: item.map { ItemRef(id: $0.id, loggedAt: $0.loggedAt) },
        base: try journal.savedReflection(for: id).fingerprint, typeEditable: false,
        showsPlace: false)
    case "template":
      guard let reflection = request.reflection else { throw BridgeError.missing("reflection") }
      guard let type = request.mediaType else { throw BridgeError.missing("mediaType") }
      var page = request.page
      page?.mediaType = type
      return Reply(
        page: page, reflection: ShownReflection(reflection.moved(onto: try template(for: type))),
        showsPlace: page.map { Self.showsPlace($0, logged: false) } ?? false)
    case "show":
      guard var reflection = request.reflection else { throw BridgeError.missing("reflection") }
      var added: UUID?
      if let kind = request.add {
        let before = Set(reflection.fields.map(\.id))
        // An own question starts with an empty prompt for the popover to fill in.
        reflection.addField(kind, prompt: kind == .custom ? "" : nil)
        added = reflection.fields.first { !before.contains($0.id) }?.id
      }
      return Reply(reflection: ShownReflection(reflection), added: added)
    case "known":
      return Reply(known: try journal.item(atPage: try pageURL(request)) != nil)
    case "open":
      guard let id = request.itemID else { throw BridgeError.missing("itemID") }
      return Reply(open: AppLink.item(id).absoluteString)
    default:
      throw BridgeError.unknownAction(request.action)
    }
  }

  /// The entry a save updates: the one logged from this page, never another. That's the entry
  /// its link finds; failing that, the entry the popover sent when it's the page as sent (its
  /// source link, or the same show and episode: an episode saved from a show page isn't found
  /// by the show's link). `nil` logs the page: the sent entry was deleted or is another one.
  private func entry(ofPage url: URL, page: Page?, sent: UUID?) throws -> UUID? {
    if let item = try journal.item(atPage: url) { return item.id }
    guard let sent, let page, let item = try journal.items().first(where: { $0.id == sent })
    else { return nil }
    if let source = page.sourceURL.flatMap(URL.init(string:)),
      try journal.item(atPage: source)?.id == sent
    {
      return sent
    }
    if page.mediaType == .series, let show = page.show, let season = page.season,
      let episode = page.episode, item.creator == show,
      item.episode == EpisodePlace(season: season, episode: episode)
    {
      return sent
    }
    return nil
  }

  /// A show's episode, found on TVmaze by name: the one an episode's page is about (by season
  /// and number when the page states them, otherwise by title), else the next one not watched;
  /// once it's all watched, its final episode again. S1 · E1 of a typed episode when TVmaze
  /// doesn't know the show.
  private func episodePage(ofShow name: String, cover: String?, episode: PageEpisode?) async
    -> Page
  {
    var page = Page(title: name, mediaType: .series)
    page.creator = name
    page.show = name
    page.coverURL = cover
    page.season = 1
    page.episode = 1
    guard let hit = await tvmazeShow(named: name), let showID = hit.externalID,
      let list = try? await series.episodes(showID: showID)
    else { return page }
    page.title = hit.title
    page.show = hit.title
    page.creator = hit.title
    page.showID = showID
    page.coverURL = hit.coverURL?.absoluteString ?? cover
    if let offered = Self.episode(episode, in: list.episodes)
      ?? (try? journal.nextEpisode(ofShow: hit.title, in: list.episodes)) ?? list.episodes.last
    {
      page.fill(with: offered)
    }
    return page
  }

  /// The episode a page is about in its show's list: at the place it states, otherwise the one
  /// whose title has the same words (case, accents and punctuation aside).
  static func episode(_ named: PageEpisode?, in episodes: [TVEpisode]) -> TVEpisode? {
    guard let named else { return nil }
    if let place = named.place, let match = episodes.first(where: { $0.place == place }) {
      return match
    }
    guard let title = named.title else { return nil }
    let words = TextMatch.words(TextMatch.normalised(title))
    guard !words.isEmpty else { return nil }
    return episodes.first { TextMatch.words(TextMatch.normalised($0.name)) == words }
  }

  private func tvmazeShow(named name: String) async -> Candidate? {
    let hits = (try? await series.search(name)) ?? []
    return hits.first { $0.title.lowercased() == name.lowercased() } ?? hits.first
  }

  /// Logs the episode at this place: TVmaze's when the show lists it, otherwise a typed episode
  /// titled by show and place.
  private func logEpisode(of show: String, place: EpisodePlace, page: Page) async throws -> UUID {
    if let showID = page.showID, let list = try? await series.episodes(showID: showID),
      let match = list.episodes.first(where: { $0.place == place })
    {
      let candidate = Candidate(
        title: show, creator: show, mediaType: .series, year: nil,
        coverURL: page.coverURL.flatMap(URL.init(string:)), sourceURL: nil, externalID: showID)
      return try journal.logEpisode(match, of: candidate).id
    }
    let typed = try journal.logItem(title: "\(show) \(place.label)", mediaType: .series)
    try journal.setEpisode(of: typed.id, show: show, season: place.season, episode: place.episode)
    return typed.id
  }

  /// A type's empty fields as the popover offers them. Series means episodes, so it gets the
  /// episode template.
  private func template(for type: MediaType) throws -> Reflection {
    type == .series ? try journal.episodeTemplate() : try journal.template(for: type)
  }

  private func pageURL(_ request: Request) throws -> URL {
    guard let text = request.url, let url = LinkResolver.url(from: text) else {
      throw BridgeError.missing("url")
    }
    return url
  }

  /// The page as the app would log a pasted link. When the page can't be reached, the tab's
  /// own title beats one made up from the link.
  private func resolve(_ url: URL, tabTitle: String?) async -> Page {
    await resolveNamingEpisode(url, tabTitle: tabTitle).page
  }

  /// The page, and which episode it's about when it's an episode's page.
  private func resolveNamingEpisode(_ url: URL, tabTitle: String?) async -> (
    page: Page, episode: PageEpisode?
  ) {
    let result = await links.resolve(url.absoluteString)
    var page =
      result.candidate.map(Page.init) ?? Page(title: url.host() ?? "", mediaType: .article)
    let tab = tabTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if result.failed, !tab.isEmpty { page.title = tab }
    page.sourceURL = page.sourceURL ?? url.absoluteString
    return (page, result.episode)
  }
}

/// A reflection as the popover shows it: each field also carries its placeholder and whether its
/// × takes a hold. The popover sends it back as typed; `Reflection` ignores the extra keys.
struct ShownReflection: Encodable {
  var rating: Int?
  var tags: [String]
  var fields: [Field]

  struct Field: Encodable {
    var id: UUID
    var kind: FieldKind
    var prompt: String?
    var answer: String
    var placeholder: Placeholder
    var hold: Bool
  }

  /// A message key of the extension's `_locales` and its substitutions.
  struct Placeholder: Encodable {
    var key: String
    var args: [String] = []
  }

  init(_ reflection: Reflection) {
    rating = reflection.rating
    tags = reflection.tags
    var seen: [FieldKind: Int] = [:]
    fields = reflection.fields.map { field in
      let position = seen[field.kind, default: 0]
      seen[field.kind] = position + 1
      return Field(
        id: field.id, kind: field.kind, prompt: field.prompt, answer: field.answer,
        placeholder: Placeholder(FieldPlaceholder(kind: field.kind, position: position)),
        hold: field.hasContent)
    }
  }
}

extension ShownReflection.Placeholder {
  init(_ placeholder: FieldPlaceholder) {
    switch placeholder {
    case .takeaway(let number): self.init(key: "placeholder_takeaway", args: [String(number)])
    case .connection: self.init(key: "placeholder_connection")
    case .review: self.init(key: "placeholder_review")
    case .note: self.init(key: "placeholder_note")
    }
  }
}

enum BridgeError: Error {
  case missing(String)
  case unknownAction(String)
}

extension SafariBridge.Page {
  mutating func fill(with episode: TVEpisode) {
    title = episode.name
    season = episode.place.season
    self.episode = episode.place.episode
    durationMinutes = episode.runtimeMinutes
    sourceURL = episode.url?.absoluteString
    externalID = episode.externalID
  }

  init(title: String, mediaType: MediaType) {
    self.title = title
    self.mediaType = mediaType
  }

  init(_ candidate: Candidate) {
    title = candidate.title
    creator = candidate.creator
    mediaType = candidate.mediaType
    coverURL = candidate.coverURL?.absoluteString
    sourceURL = candidate.sourceURL?.absoluteString
    externalID = candidate.externalID
    durationMinutes = candidate.durationMinutes
    wordCount = candidate.wordCount
  }

  init(_ item: LoggedItem) {
    title = item.title
    creator = item.creator
    mediaType = item.mediaType ?? .article
    coverURL = item.coverURL?.absoluteString
    durationMinutes = item.durationMinutes
  }

  func candidate(fallbackURL: URL) -> Candidate {
    Candidate(
      title: title, creator: creator, mediaType: mediaType,
      year: nil, coverURL: coverURL.flatMap(URL.init(string:)),
      sourceURL: sourceURL.flatMap(URL.init(string:)) ?? fallbackURL, externalID: externalID,
      durationMinutes: durationMinutes, wordCount: wordCount)
  }
}

/// One key per page, whatever the link looks like: YouTube by video ID; other pages by host
/// (without `www.`), path (without a trailing `/`) and query, minus tracking parameters and
/// the `#fragment`.
public enum PageKey {
  static let tracking: Set<String> = [
    "fbclid", "gclid", "dclid", "msclkid", "igshid", "mc_cid", "mc_eid", "ref", "ref_src", "si",
    "feature", "t",
  ]

  public static func key(for url: URL) -> String {
    if let video = LinkResolver.youTubeVideoID(in: url) { return SourceID.youtube.id(video) }
    var host = (url.host() ?? "").lowercased()
    if host.hasPrefix("www.") { host.removeFirst(4) }
    var path = url.path()
    while path.hasSuffix("/") { path.removeLast() }
    let query = (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
      .filter {
        !$0.name.lowercased().hasPrefix("utm_") && !tracking.contains($0.name.lowercased())
      }
      .map { "\($0.name)=\($0.value ?? "")" }
      .sorted()
    return "\(host)\(path)" + (query.isEmpty ? "" : "?" + query.joined(separator: "&"))
  }
}

/// Links into the app: `mull://item/<id>` opens that entry's pane.
public enum AppLink {
  public static let scheme = "mull"

  public static func item(_ id: UUID) -> URL {
    URL(string: "\(scheme)://item/\(id.uuidString)")!
  }

  public static func itemID(in url: URL) -> UUID? {
    guard url.scheme == scheme,
      url.host() == "item"
    else { return nil }
    return UUID(uuidString: url.lastPathComponent)
  }

  /// The link in a reply that the extension may open: only an entry link of mull's own, never
  /// any other app's or a web page.
  public static func openable(_ text: String) -> URL? {
    guard let url = URL(string: text), itemID(in: url) != nil else { return nil }
    return url
  }
}

extension Journal {
  /// The entry logged from this page (any form of its link), if there is one.
  public func item(atPage url: URL) throws -> LoggedItem? {
    _ = changes
    let key = PageKey.key(for: url)
    let records = try context.fetch(FetchDescriptor<ItemRecord>())
    let match = records.first { record in
      if let source = record.sourceURLString.flatMap(URL.init(string:)),
        PageKey.key(for: source) == key
      {
        return true
      }
      if let external = record.externalID {
        if external == key { return true }  // "youtube:<id>"
        if let link = SourceID.link.value(in: external).flatMap(URL.init(string:)) {
          return PageKey.key(for: link) == key
        }
      }
      return false
    }
    return match.map(LoggedItem.init)
  }
}
