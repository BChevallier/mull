import Foundation
import Testing

@testable import JournalCore

/// The Safari popover talks to the journal only through `SafariBridge`: JSON in, JSON out.
/// These tests send what the popover's JavaScript sends.
@MainActor
@Suite struct SafariBridgeTests {
  private let video = "https://www.youtube.com/watch?v=UF8uR6Z6KLc"

  private func bridge(_ journal: Journal, language: String? = nil) throws -> SafariBridge {
    SafariBridge(
      journal: journal,
      links: LinkResolver(
        transport: RoutingTransport([
          ("youtube.com/oembed", try fixture("youtube-oembed-stanford"))
        ])),
      language: language)
  }

  private func send(_ bridge: SafariBridge, _ json: String) async throws -> [String: Any] {
    let data = await bridge.handle(Data(json.utf8))
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  }

  @Test func aNewPageComesBackResolvedWithTheTypesFields() async throws {
    let journal = try Journal(location: .inMemory)

    let reply = try await send(
      try bridge(journal), #"{"action":"page","url":"\#(video)","title":"YouTube"}"#)

    let page = try #require(reply["page"] as? [String: Any])
    #expect(page["title"] as? String == "Steve Jobs' 2005 Stanford Commencement Address")
    #expect(page["creator"] as? String == "Stanford")
    #expect(page["mediaType"] as? String == "video")
    #expect(reply["item"] == nil)
    let fields = try #require(
      (reply["reflection"] as? [String: Any])?["fields"] as? [[String: Any]])
    #expect(
      fields.map { $0["kind"] as? String } == [
        "takeaway", "takeaway", "connection",
      ])
    #expect(try journal.items().isEmpty)  // looking never logs anything
  }

  /// Severance on Apple TV, Breaking Bad's episodes standing in for TVmaze's answer.
  private func appleTVBridge(_ journal: Journal, tvmaze: Bool = true) throws -> SafariBridge {
    let search = Data(
      #"[{"score":1,"show":{"id":169,"name":"Severance","premiered":"2022-02-18"}}]"#.utf8)
    var routes = [("tv.apple.com", try htmlFixture("appletv-severance"))]
    if tvmaze {
      routes += [
        ("search/shows", search),
        ("shows/169?embed=episodes", try fixture("tvmaze-breaking-bad-episodes")),
      ]
    }
    let transport = RoutingTransport(routes)
    return SafariBridge(
      journal: journal, links: LinkResolver(transport: transport),
      series: TVmazeSeriesSource(transport: transport))
  }

  private let severance =
    "https://tv.apple.com/us/show/severance/umc.cmc.1srk2goyh2q2zdxcx605w8vtx"

  @Test func anAppleTVShowPageOffersTheNextEpisode() async throws {
    let journal = try Journal(location: .inMemory)

    let reply = try await send(
      try appleTVBridge(journal), #"{"action":"page","url":"\#(severance)","title":"Apple TV"}"#)

    let page = try #require(reply["page"] as? [String: Any])
    #expect(page["title"] as? String == "Pilot")
    #expect(page["show"] as? String == "Severance")
    #expect(page["season"] as? Int == 1)
    #expect(page["episode"] as? Int == 1)
    #expect(page["mediaType"] as? String == "series")
    let fields = try #require(
      (reply["reflection"] as? [String: Any])?["fields"] as? [[String: Any]])
    #expect(fields.count == 4)  // the episode template
  }

  @Test func savingAChangedPlaceLogsThatEpisode() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try appleTVBridge(journal)
    let offered = try await send(
      bridge, #"{"action":"page","url":"\#(severance)","title":"Apple TV"}"#)
    var page = try #require(offered["page"] as? [String: Any])
    page["season"] = 2
    page["episode"] = 1
    let request: [String: Any] = [
      "action": "save", "url": severance, "page": page,
      "reflection": ["fields": [] as [Any], "tags": [] as [Any]],
    ]

    _ = await bridge.handle(try JSONSerialization.data(withJSONObject: request))

    let logged = try #require(try journal.items().first)
    #expect(logged.place == "S2 · E1")
    #expect(logged.title == "Seven Thirty-Seven")
    #expect(logged.creator == "Severance")
  }

  private func save(
    _ bridge: SafariBridge, page: [String: Any], reflection: [String: Any]? = nil
  ) async throws -> [String: Any] {
    let request: [String: Any] = [
      "action": "save", "url": severance, "page": page,
      "reflection": reflection ?? ["fields": [] as [Any], "tags": [] as [Any]],
    ]
    let data = await bridge.handle(try JSONSerialization.data(withJSONObject: request))
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
  }

  /// Watched to the end: the show page offers its final episode again (no whole-show entry).
  @Test func afterTheFinalEpisodeTheShowPageOffersItAgain() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try appleTVBridge(journal)
    var page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(severance)","title":"Apple TV"}"#)[
        "page"] as? [String: Any])
    page["season"] = 5
    page["episode"] = 16

    _ = try await save(bridge, page: page)

    let next = try await send(
      bridge, #"{"action":"page","url":"\#(severance)","title":"Apple TV"}"#)
    let offered = try #require(next["page"] as? [String: Any])
    #expect(offered["season"] as? Int == 5)
    #expect(offered["episode"] as? Int == 16)
  }

  @Test func anEditedPlaceTVmazeDoesNotListIsTitledByShowAndPlace() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try appleTVBridge(journal)
    var page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(severance)","title":"Apple TV"}"#)[
        "page"] as? [String: Any])
    page["season"] = 9
    page["episode"] = 9

    _ = try await save(bridge, page: page)

    let logged = try #require(try journal.items().first)
    #expect(logged.title == "Severance S9E9")
    #expect(logged.place == "S9 · E9")
  }

  @Test func withoutTVmazeTheShowPageOffersATypedEpisode() async throws {
    let journal = try Journal(location: .inMemory)

    let reply = try await send(
      try appleTVBridge(journal, tvmaze: false),
      #"{"action":"page","url":"\#(severance)","title":"Apple TV"}"#)

    let page = try #require(reply["page"] as? [String: Any])
    #expect(page["show"] as? String == "Severance")
    #expect(page["season"] as? Int == 1)
    #expect(page["episode"] as? Int == 1)
  }

  @Test func anAppleTVMoviePageOffersAFilm() async throws {
    let journal = try Journal(location: .inMemory)
    let movie = """
      <html><head><meta property="og:title" content="Watch F1 The Movie - Apple TV"></head></html>
      """
    let bridge = SafariBridge(
      journal: journal,
      links: LinkResolver(transport: RoutingTransport([("tv.apple.com", Data(movie.utf8))])))
    let url = "https://tv.apple.com/us/movie/f1-the-movie/umc.cmc.3t6dvnnr"

    let reply = try await send(bridge, #"{"action":"page","url":"\#(url)","title":"Apple TV"}"#)

    let page = try #require(reply["page"] as? [String: Any])
    #expect(page["title"] as? String == "F1 The Movie")
    #expect(page["mediaType"] as? String == "film")
  }

  @Test func saveLogsThePageWithItsReflection() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    let page = try await send(bridge, #"{"action":"page","url":"\#(video)"}"#)
    var reflection = try #require(page["reflection"] as? [String: Any])
    var fields = try #require(reflection["fields"] as? [[String: Any]])
    fields[0]["answer"] = "Connect the dots looking back."
    reflection["fields"] = fields
    reflection["rating"] = 5
    let save: [String: Any] = [
      "action": "save", "url": video, "page": page["page"]!, "reflection": reflection,
    ]

    let reply = try await send(
      bridge, String(decoding: try JSONSerialization.data(withJSONObject: save), as: UTF8.self))

    let item = try #require(try journal.items().first)
    #expect(item.title == "Steve Jobs' 2005 Stanford Commencement Address")
    #expect(item.creator == "Stanford")
    #expect(item.rating == 5)
    #expect(
      try journal.savedReflection(for: item.id).fields[0].answer == "Connect the dots looking back."
    )
    #expect((reply["item"] as? [String: Any])?["id"] as? String == item.id.uuidString)
  }

  @Test func aPageAlreadyLoggedShowsItsEntryInsteadOfANewOne() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    let logged = try journal.logItem(
      Candidate(
        title: "Stanford", creator: "Stanford", mediaType: .video, year: nil, coverURL: nil,
        sourceURL: URL(string: video), externalID: "youtube:UF8uR6Z6KLc"))
    var reflection = try journal.savedReflection(for: logged.id)
    reflection.fields[0].answer = "Already written."
    try journal.saveReflection(reflection, for: logged.id)

    // Another form of the same video, with tracking.
    let reply = try await send(
      bridge, #"{"action":"page","url":"https://youtu.be/UF8uR6Z6KLc?si=xyz&t=3"}"#)

    #expect((reply["item"] as? [String: Any])?["id"] as? String == logged.id.uuidString)
    let fields = try #require(
      (reply["reflection"] as? [String: Any])?["fields"] as? [[String: Any]])
    #expect(fields.first?["answer"] as? String == "Already written.")
  }

  @Test func savingAKnownPageUpdatesThatEntry() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    let logged = try essay(journal)
    let save = """
      {"action":"save","url":"https://example.com/essay","itemID":"\(logged.id.uuidString)",
       "reflection":{"rating":3,"fields":[{"id":"\(UUID().uuidString)","kind":"takeaway","answer":"Later thought"}],"tags":[]}}
      """

    _ = try await send(bridge, save)

    #expect(try journal.items().count == 1)
    #expect(try journal.savedReflection(for: logged.id).fields.map(\.answer) == ["Later thought"])
  }

  private func essay(_ journal: Journal) throws -> LoggedItem {
    try journal.logItem(
      Candidate(
        title: "Essay", creator: nil, mediaType: .article, year: nil, coverURL: nil,
        sourceURL: URL(string: "https://example.com/essay"), externalID: nil))
  }

  // MARK: A draft saves only onto the page's own entry

  /// Saves a takeaway on the essay's page, as the popover does once it knows an entry.
  private func saveEssay(
    _ bridge: SafariBridge, itemID: UUID, answer: String = "From the popover"
  ) async throws -> [String: Any] {
    try await send(
      bridge,
      """
      {"action":"save","url":"https://example.com/essay","itemID":"\(itemID.uuidString)",
       "page":{"title":"Essay","mediaType":"article","sourceURL":"https://example.com/essay"},
       "reflection":{"fields":[{"id":"\(UUID().uuidString)","kind":"takeaway","answer":"\(answer)"}],"tags":[]}}
      """)
  }

  private func answers(_ journal: Journal, _ item: LoggedItem) throws -> [String] {
    try journal.savedReflection(for: item.id).fields.map(\.answer)
  }

  @Test func savingWithAnotherEntrysIDUpdatesThePagesEntryOnly() async throws {
    let journal = try Journal(location: .inMemory)
    let page = try essay(journal)
    let other = try journal.logItem(title: "Another entry")
    let untouched = try answers(journal, other)

    let reply = try await saveEssay(try bridge(journal), itemID: other.id)

    #expect(try answers(journal, page) == ["From the popover"])
    #expect(try answers(journal, other) == untouched)
    #expect(try journal.items().count == 2)
    #expect((reply["item"] as? [String: Any])?["id"] as? String == page.id.uuidString)
  }

  @Test func savingWithAnotherEntrysIDOnAPageNotLoggedLogsIt() async throws {
    let journal = try Journal(location: .inMemory)
    let other = try journal.logItem(title: "Another entry")
    let untouched = try answers(journal, other)

    let reply = try await saveEssay(try bridge(journal), itemID: other.id)

    #expect(try answers(journal, other) == untouched)
    let logged = try #require(try journal.item(atPage: URL(string: "https://example.com/essay")!))
    #expect(logged.id != other.id)
    #expect(try answers(journal, logged) == ["From the popover"])
    #expect((reply["item"] as? [String: Any])?["id"] as? String == logged.id.uuidString)
  }

  /// The entry was deleted in the app while the popover was open: saving logs the page again.
  @Test func savingADeletedEntrysDraftLogsThePageAgain() async throws {
    let journal = try Journal(location: .inMemory)
    let gone = try essay(journal)
    try journal.deleteItem(gone.id)

    let reply = try await saveEssay(try bridge(journal), itemID: gone.id)

    #expect(reply["error"] == nil)
    let logged = try #require(try journal.items().first)
    #expect(try journal.items().count == 1)
    #expect(logged.id != gone.id)
    #expect(try answers(journal, logged) == ["From the popover"])
  }

  /// An episode saved from a show page isn't found by the page's link: saving again in the same
  /// popover updates that episode instead of logging it twice.
  @Test(arguments: [true, false])
  func savingAgainAfterAnEpisodeUpdatesThatEpisode(tvmaze: Bool) async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try appleTVBridge(journal, tvmaze: tvmaze)
    let page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(severance)","title":"Apple TV"}"#)[
        "page"] as? [String: Any])
    let first = try await save(bridge, page: page)
    let id = try #require((first["item"] as? [String: Any])?["id"] as? String)
    let reflection: [String: Any] = [
      "fields": [["id": UUID().uuidString, "kind": "takeaway", "answer": "Second save"]],
      "tags": [] as [Any],
    ]

    let request: [String: Any] = [
      "action": "save", "url": severance, "page": page, "itemID": id, "reflection": reflection,
    ]
    _ = await bridge.handle(try JSONSerialization.data(withJSONObject: request))

    let logged = try #require(try journal.items().first)
    #expect(try journal.items().count == 1)
    #expect(logged.id.uuidString == id)
    #expect(try answers(journal, logged) == ["Second save"])
  }

  /// Another episode of the show, sent as if it were the page's entry, is left alone.
  @Test func savingWithAnotherEpisodesIDLogsTheOfferedEpisode() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try appleTVBridge(journal)
    let earlier = try journal.logItem(title: "Severance S1E9", mediaType: .series)
    try journal.setEpisode(of: earlier.id, show: "Severance", season: 1, episode: 9)
    let untouched = try answers(journal, earlier)
    let page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(severance)","title":"Apple TV"}"#)[
        "page"] as? [String: Any])

    let request: [String: Any] = [
      "action": "save", "url": severance, "page": page, "itemID": earlier.id.uuidString,
      "reflection": [
        "fields": [["id": UUID().uuidString, "kind": "takeaway", "answer": "New"]],
        "tags": [] as [Any],
      ],
    ]
    _ = await bridge.handle(try JSONSerialization.data(withJSONObject: request))

    #expect(try answers(journal, earlier) == untouched)
    #expect(try journal.items().count == 2)
  }

  /// The popover keeps a draft per page with the `base` it started from: when the entry's
  /// reflection changed in the app since, the base differs and the stale draft is dropped
  /// instead of being saved over it.
  @Test func aLoggedPageSaysWhichReflectionADraftStartsFrom() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    let logged = try essay(journal)
    let ask = #"{"action":"page","url":"https://example.com/essay","title":"Essay"}"#

    let first = try #require(try await send(bridge, ask)["base"] as? String)
    #expect(try await send(bridge, ask)["base"] as? String == first)

    var reflection = try journal.savedReflection(for: logged.id)
    reflection.fields[0].answer = "Written in the app."
    try journal.saveReflection(reflection, for: logged.id)

    let changed = try #require(try await send(bridge, ask)["base"] as? String)
    #expect(changed != first)
  }

  @Test func savingGivesTheNewBase() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    let logged = try essay(journal)
    let save = """
      {"action":"save","url":"https://example.com/essay","itemID":"\(logged.id.uuidString)",
       "reflection":{"rating":3,"fields":[{"id":"\(UUID().uuidString)","kind":"takeaway","answer":"Later thought"}],"tags":[]}}
      """

    let saved = try #require(try await send(bridge, save)["base"] as? String)

    let ask = #"{"action":"page","url":"https://example.com/essay","title":"Essay"}"#
    #expect(try await send(bridge, ask)["base"] as? String == saved)
  }

  @Test func aNewPageHasNoBase() async throws {
    let journal = try Journal(location: .inMemory)
    let reply = try await send(
      try bridge(journal), #"{"action":"page","url":"\#(video)","title":"YouTube"}"#)
    #expect(reply["base"] == nil)
  }

  @Test func knownTellsTheToolbarWhetherToShowTheBadge() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    try journal.logItem(
      Candidate(
        title: "Essay", creator: "Site", mediaType: .article, year: nil, coverURL: nil,
        sourceURL: URL(string: "https://www.example.com/essay/?utm_source=x"),
        externalID: "link:https://www.example.com/essay/?utm_source=x"))

    let known = try await send(
      bridge, #"{"action":"known","url":"https://example.com/essay#part-2"}"#)
    let unknown = try await send(bridge, #"{"action":"known","url":"https://example.com/other"}"#)

    #expect(known["known"] as? Bool == true)
    #expect(unknown["known"] as? Bool == false)
  }

  @Test func offlineThePageKeepsTheTabsTitle() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = SafariBridge(
      journal: journal, links: LinkResolver(transport: FakeTransport(failing: Offline())))

    let reply = try await send(
      bridge, #"{"action":"page","url":"https://example.com/p/42","title":"A Good Essay"}"#)

    #expect((reply["page"] as? [String: Any])?["title"] as? String == "A Good Essay")
  }

  @Test func openInAppGivesTheAppLink() async throws {
    let journal = try Journal(location: .inMemory)
    let item = try journal.logItem(title: "Essay")

    let reply = try await send(
      try bridge(journal), #"{"action":"open","itemID":"\#(item.id.uuidString)"}"#)

    let link = try #require((reply["open"] as? String).flatMap(URL.init(string:)))
    #expect(AppLink.itemID(in: link) == item.id)
  }

  // MARK: How the popover shows the fields (it only renders what it's sent)

  private func fields(_ reply: [String: Any]) throws -> [[String: Any]] {
    try #require((reply["reflection"] as? [String: Any])?["fields"] as? [[String: Any]])
  }

  /// A placeholder as sent: a key of the extension's `_locales` and its substitutions.
  private func placeholders(_ fields: [[String: Any]]) -> [String] {
    fields.map { field in
      let placeholder = field["placeholder"] as? [String: Any]
      let key = placeholder?["key"] as? String ?? "none"
      let args = placeholder?["args"] as? [String] ?? []
      return ([key] + args).joined(separator: " ")
    }
  }

  private let mixed = """
    {"rating":4,"tags":["essay"],"fields":[
    {"id":"\(UUID())","kind":"takeaway","answer":"Written"},
    {"id":"\(UUID())","kind":"takeaway","answer":"  "},
    {"id":"\(UUID())","kind":"connection","answer":""},
    {"id":"\(UUID())","kind":"review","answer":""},
    {"id":"\(UUID())","kind":"custom","prompt":"Best quote?","answer":""},
    {"id":"\(UUID())","kind":"custom","prompt":" ","answer":""}]}
    """

  @Test func eachFieldSaysItsPlaceholderAndWhetherItsCrossNeedsAHold() async throws {
    let reply = try await send(
      try bridge(try Journal(location: .inMemory)),
      #"{"action":"show","reflection":\#(mixed)}"#)

    let fields = try fields(reply)
    #expect(
      placeholders(fields) == [
        "placeholder_takeaway 1", "placeholder_takeaway 2", "placeholder_connection",
        "placeholder_review", "placeholder_note", "placeholder_note",
      ])
    // Written, or an own question with a prompt: a stray click never loses it.
    #expect(fields.map { $0["hold"] as? Bool } == [true, false, false, false, true, false])
  }

  @Test func showingSendsBackWhatWasTypedAsIs() async throws {
    let sent = try #require(
      try JSONSerialization.jsonObject(with: Data(mixed.utf8)) as? [String: Any])

    let reply = try await send(
      try bridge(try Journal(location: .inMemory)),
      #"{"action":"show","reflection":\#(mixed)}"#)

    let reflection = try #require(reply["reflection"] as? [String: Any])
    #expect(reflection["rating"] as? Int == 4)
    #expect(reflection["tags"] as? [String] == ["essay"])
    let sentFields = try #require(sent["fields"] as? [[String: Any]])
    let shown = try fields(reply)
    for key in ["id", "kind", "prompt", "answer"] {
      #expect(shown.map { $0[key] as? String } == sentFields.map { $0[key] as? String })
    }
  }

  @Test func aNewPagesFieldsComeWithTheirPlaceholders() async throws {
    let reply = try await send(
      try bridge(try Journal(location: .inMemory)), #"{"action":"page","url":"\#(video)"}"#)

    let fields = try fields(reply)
    #expect(
      placeholders(fields) == [
        "placeholder_takeaway 1", "placeholder_takeaway 2", "placeholder_connection",
      ])
    #expect(fields.map { $0["hold"] as? Bool } == [false, false, false])
  }

  // MARK: The language the popover speaks (the app's, not the Mac's)

  /// The popover's own messages in a language, as the extension ships them.
  private func messages(_ language: String) throws -> [String: Any] {
    let file = URL(filePath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/SafariExtension/Resources/_locales/\(language)/messages.json")
    return try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
  }

  /// A message as the popover shows it: `$NAME$` replaced by the substitution its placeholder
  /// names, as `browser.i18n.getMessage` does.
  private func text(_ key: String, _ args: [String], in messages: [String: Any]) -> String? {
    guard let message = messages[key] as? [String: Any], var text = message["message"] as? String
    else { return nil }
    let placeholders = message["placeholders"] as? [String: [String: String]] ?? [:]
    for (name, placeholder) in placeholders {
      let index = Int(placeholder["content"]?.dropFirst() ?? "") ?? 0
      let value = index > 0 && index <= args.count ? args[index - 1] : ""
      text = text.replacingOccurrences(of: "$\(name.uppercased())$", with: value)
    }
    return text
  }

  @Test(arguments: ["en", "fr", "de"])
  func everyReplySaysTheLanguageChosenInTheApp(language: String) async throws {
    let bridge = try bridge(try Journal(location: .inMemory), language: language)

    let page = try await send(bridge, #"{"action":"page","url":"\#(video)"}"#)
    let shown = try await send(bridge, #"{"action":"show","reflection":\#(mixed)}"#)

    #expect(page["lang"] as? String == language)
    #expect(shown["lang"] as? String == language)
  }

  /// "System": no language, so the popover keeps following the Mac's.
  @Test func withSystemChosenTheReplySaysNoLanguage() async throws {
    let reply = try await send(
      try bridge(try Journal(location: .inMemory)), #"{"action":"page","url":"\#(video)"}"#)

    #expect(reply["lang"] == nil)
  }

  @Test(arguments: [
    ("en", ["Takeaway 1", "Takeaway 2", "Connection", "Review", "Note", "Note"]),
    ("fr", ["Idée 1", "Idée 2", "Écho", "Avis", "Remarque", "Remarque"]),
    ("de", ["Erkenntnis 1", "Erkenntnis 2", "Bezug", "Fazit", "Notiz", "Notiz"]),
  ])
  func theFieldLabelsSentReadInThatLanguage(language: String, labels: [String]) async throws {
    let reply = try await send(
      try bridge(try Journal(location: .inMemory), language: language),
      #"{"action":"show","reflection":\#(mixed)}"#)

    let messages = try messages(try #require(reply["lang"] as? String))
    let shown = try fields(reply).map { field -> String? in
      let placeholder = field["placeholder"] as? [String: Any]
      return text(
        placeholder?["key"] as? String ?? "", placeholder?["args"] as? [String] ?? [],
        in: messages)
    }
    #expect(shown == labels)
  }

  private func add(_ kind: String, to fields: String) async throws -> [String: Any] {
    try await send(
      try bridge(try Journal(location: .inMemory)),
      #"{"action":"show","add":"\#(kind)","reflection":{"tags":[],"fields":[\#(fields)]}}"#)
  }

  private func field(_ kind: String, _ answer: String = "") -> String {
    #"{"id":"\#(UUID())","kind":"\#(kind)","answer":"\#(answer)"}"#
  }

  @Test func aNewTakeawayGoesAfterTheLastOne() async throws {
    let reply = try await add(
      "takeaway",
      to: [field("takeaway", "One"), field("connection"), field("custom")].joined(
        separator: ","))

    let fields = try fields(reply)
    #expect(
      fields.map { $0["kind"] as? String } == ["takeaway", "takeaway", "connection", "custom"])
    #expect(reply["added"] as? String == fields[1]["id"] as? String)
    #expect(fields[1]["answer"] as? String == "")
    #expect(placeholders(fields)[1] == "placeholder_takeaway 2")
    #expect(fields[1]["hold"] as? Bool == false)
  }

  @Test func aFirstTakeawayGoesBeforeEverythingElse() async throws {
    let reply = try await add("takeaway", to: field("connection"))

    let fields = try fields(reply)
    #expect(fields.map { $0["kind"] as? String } == ["takeaway", "connection"])
    #expect(reply["added"] as? String == fields[0]["id"] as? String)
  }

  @Test func anOwnQuestionGoesAtTheEndWithAnEmptyPrompt() async throws {
    let reply = try await add(
      "custom", to: [field("takeaway"), field("review")].joined(separator: ","))

    let fields = try fields(reply)
    #expect(fields.map { $0["kind"] as? String } == ["takeaway", "review", "custom"])
    #expect(fields[2]["prompt"] as? String == "")
    #expect(reply["added"] as? String == fields[2]["id"] as? String)
  }

  /// A page from elsewhere, TVmaze knowing Breaking Bad (show 169).
  private func pageBridge(
    _ journal: Journal, host: String, page: String
  ) throws -> (SafariBridge, RoutingTransport) {
    try pageBridge(journal, host: host, html: try htmlFixture(page))
  }

  private func pageBridge(
    _ journal: Journal, host: String, html: Data
  ) throws -> (SafariBridge, RoutingTransport) {
    let search = Data(
      #"[{"score":1,"show":{"id":169,"name":"Breaking Bad","premiered":"2008-01-20"}}]"#.utf8)
    let transport = RoutingTransport([
      (host, html),
      ("search/shows", search),
      ("shows/169?embed=episodes", try fixture("tvmaze-breaking-bad-episodes")),
    ])
    let bridge = SafariBridge(
      journal: journal, links: LinkResolver(transport: transport),
      series: TVmazeSeriesSource(transport: transport))
    return (bridge, transport)
  }

  @Test(arguments: [
    ("https://www.imdb.com/title/tt0903747/", "page-imdb-breaking-bad"),
    ("https://www.imdb.com/title/tt0959621/", "page-imdb-breaking-bad-pilot"),
  ])
  func anIMDbSeriesOrEpisodePageOffersTheShowsNextEpisode(url: String, page: String)
    async throws
  {
    let journal = try Journal(location: .inMemory)
    let (bridge, transport) = try pageBridge(journal, host: "imdb.com", page: page)

    let reply = try await send(bridge, #"{"action":"page","url":"\#(url)","title":"IMDb"}"#)

    let offered = try #require(reply["page"] as? [String: Any])
    #expect(offered["show"] as? String == "Breaking Bad")
    #expect(offered["title"] as? String == "Pilot")
    #expect(offered["season"] as? Int == 1)
    #expect(offered["episode"] as? Int == 1)
    #expect(offered["mediaType"] as? String == "series")
    let asked = transport.requested.first { $0.path().contains("search/shows") }
    #expect(asked?.query()?.contains("q=Breaking%20Bad") == true)  // the show's name alone
    let fields = try #require(
      (reply["reflection"] as? [String: Any])?["fields"] as? [[String: Any]])
    #expect(fields.count == 4)  // the episode template
  }

  /// Pilot watched, so the show's next episode is S1 · E2.
  private func watchedPilot(_ journal: Journal) throws {
    let pilot = try journal.logItem(title: "Breaking Bad S1E1", mediaType: .series)
    try journal.setEpisode(of: pilot.id, show: "Breaking Bad", season: 1, episode: 1)
  }

  @Test func anEpisodePageOffersThatEpisodeRatherThanTheNextOne() async throws {
    let journal = try Journal(location: .inMemory)  // nothing watched: the next one is Pilot
    let (bridge, _) = try pageBridge(
      journal, host: "imdb.com", page: "page-imdb-breaking-bad-cats-in-the-bag")

    let reply = try await send(
      bridge, #"{"action":"page","url":"https://www.imdb.com/title/tt1054724/"}"#)

    let offered = try #require(reply["page"] as? [String: Any])
    #expect(offered["show"] as? String == "Breaking Bad")
    #expect(offered["showID"] as? String == "tvmaze:169")
    #expect(offered["title"] as? String == "Cat's in the Bag...")
    #expect(offered["season"] as? Int == 1)
    #expect(offered["episode"] as? Int == 2)
    #expect(offered["externalID"] as? String == "tvmaze-episode:12193")
    #expect(reply["showsPlace"] as? Bool == true)
  }

  @Test func anEpisodePageStatingItsPlaceOffersTheEpisodeThere() async throws {
    let journal = try Journal(location: .inMemory)
    // The page's title in another language than TVmaze's: its place still finds it.
    let page = Data(
      """
      <html><head>
      <meta property="og:title" content="&quot;Breaking Bad&quot; Piqué par une abeille morte (TV Episode 2009)"/>
      <meta property="og:type" content="video.episode"/>
      <meta property="og:description" content="S2.E3 ∙ Walt et Jesse effacent leurs traces."/>
      </head><body></body></html>
      """.utf8)
    let (bridge, _) = try pageBridge(journal, host: "imdb.com", html: page)

    let reply = try await send(
      bridge, #"{"action":"page","url":"https://www.imdb.com/title/tt1232248/"}"#)

    let offered = try #require(reply["page"] as? [String: Any])
    #expect(offered["title"] as? String == "Bit by a Dead Bee")
    #expect(offered["season"] as? Int == 2)
    #expect(offered["episode"] as? Int == 3)
  }

  @Test func anEpisodeTheShowDoesNotListFallsBackToTheNextOne() async throws {
    let journal = try Journal(location: .inMemory)
    try watchedPilot(journal)
    let page = Data(
      """
      <html><head>
      <meta property="og:title" content="&quot;Breaking Bad&quot; A Minisode Nobody Listed (TV Episode 2009)"/>
      <meta property="og:type" content="video.episode"/>
      </head><body></body></html>
      """.utf8)
    let (bridge, _) = try pageBridge(journal, host: "imdb.com", html: page)

    let reply = try await send(
      bridge, #"{"action":"page","url":"https://www.imdb.com/title/tt0000001/"}"#)

    let offered = try #require(reply["page"] as? [String: Any])
    #expect(offered["title"] as? String == "Cat's in the Bag...")
    #expect(offered["season"] as? Int == 1)
    #expect(offered["episode"] as? Int == 2)
  }

  @Test func aShowPageStillOffersTheNextEpisode() async throws {
    let journal = try Journal(location: .inMemory)
    try watchedPilot(journal)
    let (bridge, _) = try pageBridge(journal, host: "imdb.com", page: "page-imdb-breaking-bad")

    let reply = try await send(
      bridge, #"{"action":"page","url":"https://www.imdb.com/title/tt0903747/"}"#)

    let offered = try #require(reply["page"] as? [String: Any])
    #expect(offered["title"] as? String == "Cat's in the Bag...")
    #expect(offered["episode"] as? Int == 2)
  }

  @Test func aFilmPageOffersAFilmWithTheFilmTemplate() async throws {
    let journal = try Journal(location: .inMemory)
    let url = "https://letterboxd.com/film/12-angry-men/"
    let (bridge, _) = try pageBridge(
      journal, host: "letterboxd.com", page: "page-letterboxd-12-angry-men")

    let reply = try await send(bridge, #"{"action":"page","url":"\#(url)"}"#)

    let page = try #require(reply["page"] as? [String: Any])
    #expect(page["title"] as? String == "12 Angry Men")
    #expect(page["creator"] as? String == "Sidney Lumet")
    #expect(page["mediaType"] as? String == "film")
    let fields = try #require(
      (reply["reflection"] as? [String: Any])?["fields"] as? [[String: Any]])
    #expect(
      fields.map { $0["kind"] as? String }
        == (try journal.template(for: .film)).fields.map(\.kind.rawValue))

    _ = try await send(
      bridge,
      String(
        decoding: try JSONSerialization.data(withJSONObject: [
          "action": "save", "url": url, "page": page,
          "reflection": ["fields": [] as [Any], "tags": [] as [Any]],
        ]), as: UTF8.self))

    let logged = try #require(try journal.items().first)
    #expect(logged.mediaType == .film)
    #expect(logged.title == "12 Angry Men")
    #expect(logged.creator == "Sidney Lumet")
  }

  @Test func aBookPageOffersABook() async throws {
    let journal = try Journal(location: .inMemory)
    let url = "https://www.goodreads.com/book/show/68428.The_Final_Empire"
    let (bridge, _) = try pageBridge(
      journal, host: "goodreads.com", page: "page-goodreads-mistborn")

    let reply = try await send(bridge, #"{"action":"page","url":"\#(url)"}"#)

    let page = try #require(reply["page"] as? [String: Any])
    #expect(page["mediaType"] as? String == "book")
    #expect(page["creator"] as? String == "Brandon Sanderson")
  }

  // MARK: Choosing another type before saving

  private func json(_ object: [String: Any]) throws -> String {
    String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
  }

  /// Asks for a type's fields, carrying over what was typed in `reflection`.
  private func switchType(
    to type: String, from reflection: String, journal: Journal? = nil
  ) async throws -> [String: Any] {
    try await send(
      try bridge(try journal ?? Journal(location: .inMemory)),
      #"{"action":"template","mediaType":"\#(type)","reflection":\#(reflection)}"#)
  }

  /// Series means episodes, so it gets the episode template (whatever the page was).
  @Test(arguments: MediaType.allCases)
  func choosingATypeGivesThatTypesFields(type: MediaType) async throws {
    let journal = try Journal(location: .inMemory)
    let expected =
      type == .series ? try journal.episodeTemplate() : try journal.template(for: type)

    let reply = try await switchType(
      to: type.rawValue, from: #"{"tags":[],"fields":[]}"#, journal: journal)

    let fields = try fields(reply)
    #expect(fields.map { $0["kind"] as? String } == expected.fields.map(\.kind.rawValue))
    #expect(placeholders(fields).first == "placeholder_takeaway 1")
  }

  @Test func switchingTypeKeepsTheTextOfFieldsBothTemplatesHave() async throws {
    let first = UUID()
    let typed = """
      {"rating":4,"tags":["essay"],"fields":[
      {"id":"\(first)","kind":"takeaway","answer":"One"},
      {"id":"\(UUID())","kind":"takeaway","answer":""},
      {"id":"\(UUID())","kind":"connection","answer":"Like that talk"}]}
      """

    let reply = try await switchType(to: "book", from: typed)

    let fields = try fields(reply)
    #expect(
      fields.map { $0["kind"] as? String } == ["takeaway", "takeaway", "connection", "review"])
    #expect(fields.map { $0["answer"] as? String } == ["One", "", "Like that talk", ""])
    #expect(fields[0]["id"] as? String == first.uuidString)
    let reflection = try #require(reply["reflection"] as? [String: Any])
    #expect(reflection["rating"] as? Int == 4)
    #expect(reflection["tags"] as? [String] == ["essay"])
  }

  /// A video has no review: an empty one goes, a written one stays (nothing typed is lost).
  @Test func switchingTypeNeverDropsWrittenText() async throws {
    let typed = """
      {"tags":[],"fields":[
      {"id":"\(UUID())","kind":"takeaway","answer":""},
      {"id":"\(UUID())","kind":"connection","answer":""},
      {"id":"\(UUID())","kind":"review","answer":"Too long"},
      {"id":"\(UUID())","kind":"custom","prompt":"Best quote?","answer":""},
      {"id":"\(UUID())","kind":"custom","prompt":"","answer":""}]}
      """

    let reply = try await switchType(to: "video", from: typed)

    let fields = try fields(reply)
    #expect(
      fields.map { $0["kind"] as? String } == [
        "takeaway", "takeaway", "connection", "review", "custom",
      ])
    #expect(fields[3]["answer"] as? String == "Too long")
    #expect(fields[4]["prompt"] as? String == "Best quote?")
  }

  @Test func anUnknownTypeIsRefused() async throws {
    let reply = try await switchType(to: "poem", from: #"{"tags":[],"fields":[]}"#)

    #expect(reply["error"] != nil)
    #expect(reply["reflection"] == nil)
  }

  @Test func savingWithAnotherTypeLogsTheEntryAsThatType() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    var page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(video)"}"#)["page"] as? [String: Any])
    page["mediaType"] = "podcastEpisode"

    _ = try await send(
      bridge,
      try json([
        "action": "save", "url": video, "page": page,
        "reflection": ["fields": [] as [Any], "tags": [] as [Any]],
      ]))

    let logged = try #require(try journal.items().first)
    #expect(logged.mediaType == .podcastEpisode)
    #expect(logged.title == "Steve Jobs' 2005 Stanford Commencement Address")
  }

  /// An offered episode changed to a film is a film, not that episode.
  @Test func anEpisodeChangedToAnotherTypeIsNotLoggedAsAnEpisode() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try appleTVBridge(journal)
    var page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(severance)"}"#)["page"]
        as? [String: Any])
    page["mediaType"] = "film"

    _ = try await save(bridge, page: page)

    let logged = try #require(try journal.items().first)
    #expect(logged.mediaType == .film)
    #expect(logged.place == nil)
  }

  @Test func savingWithAnUnknownTypeIsRefused() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    var page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(video)"}"#)["page"] as? [String: Any])
    page["mediaType"] = "poem"

    let reply = try await send(
      bridge,
      try json([
        "action": "save", "url": video, "page": page,
        "reflection": ["fields": [] as [Any], "tags": [] as [Any]],
      ]))

    #expect(reply["error"] != nil)
    #expect(try journal.items().isEmpty)
  }

  // MARK: What the popover shows about a page's type

  @Test func aNewPageOffersEveryTypeInTheMenusOrder() async throws {
    let reply = try await send(
      try bridge(try Journal(location: .inMemory)),
      #"{"action":"page","url":"\#(video)","title":"YouTube"}"#)

    #expect(
      reply["types"] as? [String] == [
        "article", "video", "podcastEpisode", "book", "film", "series",
      ])
    #expect(reply["typeEditable"] as? Bool == true)
    #expect(reply["showsPlace"] as? Bool == false)
  }

  /// A saved entry's type is changed in the app, not in the popover.
  @Test func aLoggedPagesTypeIsNotEditable() async throws {
    let journal = try Journal(location: .inMemory)
    _ = try essay(journal)

    let reply = try await send(
      try bridge(journal), #"{"action":"page","url":"https://example.com/essay"}"#)

    #expect(reply["typeEditable"] as? Bool == false)
    #expect(reply["showsPlace"] as? Bool == false)
  }

  @Test func anOfferedEpisodeShowsItsSeasonAndEpisode() async throws {
    let reply = try await send(
      try appleTVBridge(try Journal(location: .inMemory)),
      #"{"action":"page","url":"\#(severance)"}"#)

    #expect(reply["typeEditable"] as? Bool == true)
    #expect(reply["showsPlace"] as? Bool == true)
  }

  /// Switching an offered episode to Film hides season and episode; back to Series shows them.
  @Test func anEpisodeSwitchedToFilmHidesItsPlace() async throws {
    let bridge = try appleTVBridge(try Journal(location: .inMemory))
    let page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(severance)"}"#)["page"]
        as? [String: Any])
    let empty: [String: Any] = ["fields": [] as [Any], "tags": [] as [Any]]

    let film = try await send(
      bridge,
      try json(["action": "template", "mediaType": "film", "page": page, "reflection": empty]))
    let filmPage = try #require(film["page"] as? [String: Any])
    #expect(filmPage["mediaType"] as? String == "film")
    #expect(filmPage["season"] as? Int == 1)  // kept, in case it goes back to Series
    #expect(film["showsPlace"] as? Bool == false)

    let back = try await send(
      bridge,
      try json(["action": "template", "mediaType": "series", "page": filmPage, "reflection": empty])
    )
    #expect((back["page"] as? [String: Any])?["mediaType"] as? String == "series")
    #expect(back["showsPlace"] as? Bool == true)
  }

  /// A page that wasn't offered as an episode has no place to show, even as Series.
  @Test func aPageSwitchedToSeriesShowsNoPlace() async throws {
    let bridge = try bridge(try Journal(location: .inMemory))
    let page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(video)"}"#)["page"] as? [String: Any])

    let reply = try await send(
      bridge,
      try json([
        "action": "template", "mediaType": "series", "page": page,
        "reflection": ["fields": [] as [Any], "tags": [] as [Any]],
      ]))

    #expect(reply["showsPlace"] as? Bool == false)
  }

  /// Once saved, the page is an entry: its type is fixed and the place no longer shows.
  @Test func afterSavingTheTypeIsNoLongerEditable() async throws {
    let bridge = try appleTVBridge(try Journal(location: .inMemory))
    let page = try #require(
      try await send(bridge, #"{"action":"page","url":"\#(severance)"}"#)["page"]
        as? [String: Any])

    let reply = try await save(bridge, page: page)

    #expect(reply["typeEditable"] as? Bool == false)
    #expect(reply["showsPlace"] as? Bool == false)
  }

  // MARK: Drafts

  private func page(
    _ bridge: SafariBridge, _ url: String, draft: [String: Any]
  ) async throws -> [String: Any] {
    try await send(bridge, try json(["action": "page", "url": url, "draft": draft]))
  }

  @Test func aNewPagesDraftComesBackWithItsType() async throws {
    let reply = try await page(
      try bridge(try Journal(location: .inMemory)), video, draft: ["mediaType": "book"])

    #expect(reply["keepsDraft"] as? Bool == true)
    #expect((reply["page"] as? [String: Any])?["mediaType"] as? String == "book")
    #expect(reply["typeEditable"] as? Bool == true)
  }

  /// An episode left as a film in a draft comes back as a film, without its place.
  @Test func anEpisodesDraftAsAFilmHidesThePlace() async throws {
    let reply = try await page(
      try appleTVBridge(try Journal(location: .inMemory)), severance,
      draft: ["mediaType": "film"])

    #expect(reply["keepsDraft"] as? Bool == true)
    #expect((reply["page"] as? [String: Any])?["mediaType"] as? String == "film")
    #expect(reply["showsPlace"] as? Bool == false)
  }

  /// A logged page's draft keeps its text, but the entry's type stays.
  @Test func aLoggedPagesDraftKeepsTheEntrysType() async throws {
    let journal = try Journal(location: .inMemory)
    let bridge = try bridge(journal)
    let logged = try essay(journal)
    let base = try journal.savedReflection(for: logged.id).fingerprint

    let reply = try await page(
      bridge, "https://example.com/essay", draft: ["mediaType": "book", "base": base])

    #expect(reply["keepsDraft"] as? Bool == true)
    #expect((reply["page"] as? [String: Any])?["mediaType"] as? String == "article")
  }

  /// A draft begun before the entry changed in the app would overwrite that change: dropped.
  @Test func aDraftFromBeforeTheEntryChangedIsDropped() async throws {
    let journal = try Journal(location: .inMemory)
    _ = try essay(journal)

    let reply = try await page(
      try bridge(journal), "https://example.com/essay",
      draft: ["mediaType": "article", "base": "older"])

    #expect(reply["keepsDraft"] as? Bool == false)
  }

  /// A draft of an entry since deleted in the app is dropped, type and all.
  @Test func aDraftOfADeletedEntryIsDropped() async throws {
    let reply = try await page(
      try bridge(try Journal(location: .inMemory)), video,
      draft: ["mediaType": "book", "base": "gone"])

    #expect(reply["keepsDraft"] as? Bool == false)
    #expect((reply["page"] as? [String: Any])?["mediaType"] as? String == "video")
  }

  @Test func withoutADraftTheReplySaysNothingAboutOne() async throws {
    let reply = try await send(
      try bridge(try Journal(location: .inMemory)), #"{"action":"page","url":"\#(video)"}"#)
    #expect(reply["keepsDraft"] == nil)
  }

  /// The handler's reply when the journal can't be opened still says the app's language, so
  /// the popover's error reads in it.
  @Test(arguments: ["fr", nil] as [String?])
  func theJournalUnavailableReplySaysTheLanguage(language: String?) throws {
    let data = SafariBridge.journalUnavailable(language: language)

    let reply = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(reply["error"] as? String == "journal")
    #expect(reply["lang"] as? String == language)
  }

  @Test func nonsenseGetsAnErrorNotACrash() async throws {
    let reply = try await send(try bridge(try Journal(location: .inMemory)), #"{"action":"fly"}"#)
    #expect(reply["error"] != nil)
  }
}

@Suite struct PageKeyTests {
  @Test func theSamePageInDifferentClothesHasOneKey() {
    let key = { PageKey.key(for: URL(string: $0)!) }
    #expect(
      key("https://www.example.com/essay/?utm_source=x#top") == key("https://example.com/essay"))
    #expect(key("https://example.com/a?id=1&fbclid=2") == key("https://example.com/a?id=1"))
    #expect(key("https://example.com/a?id=1") != key("https://example.com/a?id=2"))
    #expect(key("https://youtu.be/UF8uR6Z6KLc") == key(video))
  }

  private let video = "https://m.youtube.com/watch?v=UF8uR6Z6KLc&feature=share"
}

@Suite struct AppLinkTests {
  @Test func itemLinksRoundTrip() {
    let id = UUID()
    #expect(AppLink.itemID(in: AppLink.item(id)) == id)
    #expect(AppLink.itemID(in: URL(string: "mull://item/not-a-uuid")!) == nil)
    #expect(AppLink.itemID(in: URL(string: "https://example.com/item/\(id)")!) == nil)
  }

  /// The extension opens links the popover's reply names: only mull's own entry links.
  @Test func onlyMullsOwnLinksAreOpened() {
    let id = UUID()
    #expect(AppLink.openable(AppLink.item(id).absoluteString) == AppLink.item(id))
    for other in [
      "https://example.com", "file:///Applications/Calculator.app", "mull://settings",
      "mull://item/not-a-uuid", "ftp://item/\(id)", "x-apple.systempreferences:", "", "mull:",
    ] {
      #expect(AppLink.openable(other) == nil, "\(other)")
    }
  }
}

func htmlFixture(_ name: String) throws -> Data {
  let url = try #require(
    Bundle(for: BundleToken.self).url(forResource: name, withExtension: "html"))
  return try Data(contentsOf: url)
}
