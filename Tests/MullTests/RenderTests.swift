import JournalCore
import SwiftUI
import Testing

@testable import Mull

/// Visual checks: `scripts/render.sh <test>` writes PNGs to look at. Add a test per screen
/// you're changing; keep them, they're cheap and skipped in check.sh.
/// Serialized: the zoomed renders set the app's zoom, which every render reads.
@MainActor
@Suite(.enabled(if: rendersEnabled), .serialized)
struct RenderTests {
  @Test func cards() async throws {
    let journal = try await sampleJournal()
    let items = try journal.items()
    try await renderPNG(
      VStack(alignment: .leading, spacing: 14) {
        HStack(spacing: 14) { ForEach(items) { ItemCard(item: $0, isSelected: false) } }
        HStack(spacing: 14) {  // squeezed, as when the pane is open
          ForEach(items) { ItemCard(item: $0, isSelected: false).frame(width: 190) }
        }
      }
      .padding(30),
      size: CGSize(width: 1240, height: 420), name: "cards")
  }

  /// The library with an entry open beside it (the gallery narrows; the selected card shows it).
  @Test func libraryWithPane() async throws {
    let journal = try await sampleJournal()
    let item = try #require(try journal.items().dropFirst(2).first)
    try await renderPNG(
      ContentView(
        journal: journal, lookup: Lookup(sources: []), navigation: Navigation(selection: item.id)),
      size: CGSize(width: 1280, height: 820), name: "library-with-pane")
  }

  #if os(macOS)
    /// The Library in a real window at rest: the tabs below the title strip, no bar.
    @Test func libraryWindow() async throws {
      let journal = try await sampleJournal()
      try await renderWindowPNG(
        ContentView(journal: journal, lookup: Lookup(sources: [])),
        size: CGSize(width: 1280, height: 820), name: "library-window")
    }

    /// Scrolled down: the bar covers the title strip, the cards blurred under it.
    @Test func libraryWindowScrolled() async throws {
      let journal = try await sampleJournal()
      try await renderWindowPNG(
        ContentView(journal: journal, lookup: Lookup(sources: [])),
        size: CGSize(width: 1280, height: 820), scrolled: 300, name: "library-window-scrolled")
    }

    /// Scrolled with an entry open: the pane stays over the bar, from the top of the window.
    @Test func libraryWindowScrolledWithPane() async throws {
      let journal = try await sampleJournal()
      let item = try #require(try journal.items().dropFirst(2).first)
      try await renderWindowPNG(
        ContentView(
          journal: journal, lookup: Lookup(sources: []),
          navigation: Navigation(selection: item.id)),
        size: CGSize(width: 1280, height: 820), scrolled: 300,
        name: "library-window-scrolled-pane")
    }

    /// The Collections tab scrolled: the cards pass under the bar.
    @Test func collectionsWindowScrolled() async throws {
      let journal = try await Self.overview()
      try await renderWindowPNG(
        ContentView(
          journal: journal, lookup: Lookup(sources: []), navigation: Navigation(tab: .collections)
        ),
        size: CGSize(width: 1280, height: 820), scrolled: 260, name: "collections-window-scrolled")
    }
  #endif

  /// The medium chips above the search hits, with Books chosen.
  @Test func mediumChips() async throws {
    try await renderPNG(
      MediumChips(
        media: [nil, .book, .film, .series, .podcastEpisode, .video], medium: .constant(.book)
      )
      .padding(20).background(Theme.surface),
      size: CGSize(width: 520, height: 80), name: "medium-chips")
  }

  /// The overview's collections: Acquired (episodes with lengths, its own cover), Stefan Zweig
  /// (books: counted in items), Breaking Bad (nothing lit), and a finished book series.
  @MainActor
  static func overview() async throws -> Journal {
    let (journal, _, _) = try await Self.wall()
    func slots(_ count: Int, _ type: MediaType, minutes: Int? = nil, titled: (Int) -> String)
      -> [CollectionSlot]
    {
      (1...count).map {
        CollectionSlot(
          id: "\(type):\($0)", title: titled($0), mediaType: type, year: 2000 + $0,
          durationMinutes: minutes)
      }
    }
    var books = slots(14, .book) { "Book \($0)" }
    books[2].title = "Schachnovelle"
    try journal.logItem(
      Candidate(
        title: "Schachnovelle", creator: "Stefan Zweig", mediaType: .book, year: 1942,
        coverURL: nil, sourceURL: nil, externalID: nil))
    try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Stefan Zweig", sourceID: "wikidata:Q78491", slots: books))
    try journal.addCollection(
      FoundCollection(
        kind: .series, title: "Breaking Bad", sourceID: "tvmaze:169",
        slots: slots(62, .series, minutes: 47) { "Episode \($0)" }))
    let trilogy = try journal.addCollection(
      FoundCollection(
        kind: .filmSeries, title: "The Before Trilogy", sourceID: "wikidata:Q1",
        slots: ["Before Sunrise", "Before Sunset", "Before Midnight"].enumerated().map {
          CollectionSlot(id: "before:\($0)", title: $1, mediaType: .film, durationMinutes: 105)
        }))
    for slot in try #require(try journal.collection(trilogy)).slots {
      try journal.logSlot(slot.id)
    }
    return journal
  }

  private func overviewPage(
    _ journal: Journal, collector: Collector? = nil, onlyFinished: Bool = false
  ) -> some View {
    ScrollView {
      CollectionsView(
        journal: journal, collector: collector ?? Collector(journal: journal),
        onlyFinished: .constant(onlyFinished)
      )
      .padding(40)
    }
    .background(Theme.background).foregroundStyle(Theme.ink)
  }

  /// The Collections tab: a podcast collecting, and every collection, the last opened first.
  @Test func collections() async throws {
    let journal = try await Self.overview()
    // One collection still being gathered (its sources never answer here).
    let collector = Collector(journal: journal) { _ in
      try await Task.sleep(for: .seconds(60))
      return nil
    }
    let acquired = CollectionOffer(kind: .podcast, title: "Acquired", sourceID: "itunes:1")
    Task { await collector.collect(acquired) }
    await Task.yield()
    try await renderPNG(
      ScrollView {
        VStack(alignment: .leading, spacing: 30) {
          CollectionsView(journal: journal, collector: collector, onlyFinished: .constant(false))
        }
        .padding(40)
      }
      .background(Theme.background).foregroundStyle(Theme.ink),
      size: CGSize(width: 900, height: 640), name: "collections")
  }

  @Test func collectionsFinished() async throws {
    let journal = try await Self.overview()
    try await renderPNG(
      overviewPage(journal, onlyFinished: true), size: CGSize(width: 900, height: 400),
      name: "collections-finished")
  }

  /// The setting on: each collection's squares under its card.
  @Test func collectionsGrid() async throws {
    let journal = try await Self.overview()
    UserDefaults.standard.set(true, forKey: OverviewSettings.showsGridKey)
    defer { UserDefaults.standard.removeObject(forKey: OverviewSettings.showsGridKey) }
    try await renderPNG(
      overviewPage(journal), size: CGSize(width: 900, height: 760), name: "collections-grid")
  }

  /// The whole window on the Collections tab, squares on: the cards against the header.
  @Test func collectionsWindow() async throws {
    let journal = try await Self.overview()
    UserDefaults.standard.set(true, forKey: OverviewSettings.showsGridKey)
    defer { UserDefaults.standard.removeObject(forKey: OverviewSettings.showsGridKey) }
    try await renderPNG(
      ContentView(
        journal: journal, lookup: Lookup(sources: []), navigation: Navigation(tab: .collections)),
      size: CGSize(width: 1280, height: 900), name: "collections-window")
  }

  /// The search field's loading ring, large and small, at four points of its cycle: whole,
  /// a quarter erased, nearly gone, half drawn again.
  @Test func loadingRing() async throws {
    try await renderPNG(
      VStack(spacing: 24) {
        ForEach([120.0, Theme.loadingRing], id: \.self) { side in
          HStack(spacing: 24) {
            ForEach([0, 0.125, 0.45, 0.75], id: \.self) { phase in
              let shown = LoadingRing.shown(at: phase)
              LoadingRing.Coil()
                .trim(from: shown.lowerBound, to: shown.upperBound)
                .stroke(
                  Theme.gold, style: StrokeStyle(lineWidth: side > 50 ? 3 : 1, lineCap: .round)
                )
                .frame(width: side, height: side)
            }
          }
        }
      }
      .padding(30).background(Theme.background),
      size: CGSize(width: 640, height: 260), name: "loading-ring")
  }

  /// Slot covers that aren't square, lit and unlit: whole and centred in their squares.
  @Test func slotCoversFit() async throws {
    let tall = try sampleCover("slot-tall", width: 400, height: 600)
    let wide = try sampleCover("slot-wide", width: 600, height: 340)
    await prefetchCollectionCover(tall)
    await prefetchCollectionCover(wide)
    try await renderPNG(
      HStack(spacing: 16) {
        let covers = [(tall, true), (tall, false), (wide, true), (wide, false)]
        ForEach(covers.indices, id: \.self) { index in
          SlotCover(url: covers[index].0, isLit: covers[index].1)
            .frame(width: Theme.wallCard, height: Theme.wallCard)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 6))
            .clipped()
        }
      }
      .padding(30).background(Theme.background),
      size: CGSize(width: 640, height: 200), name: "slot-covers-fit")
  }

  /// A book series with covers of several shapes, its first book logged: for the cover picker.
  @MainActor
  static func pickerJournal() async throws -> (Journal, UUID, LoggedItem) {
    let journal = try Journal(location: .inMemory)
    let covers = [
      try sampleCover("picker-tall", width: 400, height: 600),
      try sampleCover("picker-wide", width: 600, height: 340),
      try sampleCover("picker-square", width: 500, height: 500),
      try sampleCover("picker-narrow", width: 300, height: 600),
    ]
    for cover in covers { await prefetchCollectionCover(cover) }
    let id = try journal.addCollection(
      FoundCollection(
        kind: .bookSeries, title: "Keeper of the Lost Cities", sourceID: "wikidata:Q56307612",
        slots: ["Keeper of the Lost Cities", "Exile", "Everblaze", "Neverseen", "Lodestar"]
          .enumerated().map { index, title in
            CollectionSlot(
              id: "kotlc:\(index)", title: title, mediaType: .book,
              coverURL: covers[index % covers.count])
          }))
    let item = try journal.logItem(
      Candidate(
        title: "Keeper of the Lost Cities", creator: "Shannon Messenger", mediaType: .book,
        year: 2012, coverURL: covers[0], sourceURL: nil, externalID: nil))
    try journal.setCover(covers[0], ofEntry: item.id)
    return (journal, id, item)
  }

  /// Choosing an entry's cover on the Mac: the sources (none here), the collection's covers, the
  /// current one framed in gold, and back to its own.
  @Test func coverPicker() async throws {
    let (journal, id, item) = try await Self.pickerJournal()
    try await renderPNG(
      CoverPicker(
        journal: journal, target: .entry(item, collection: id), lookup: Lookup(sources: []),
        close: {}),
      size: CGSize(width: 560, height: 520), name: "cover-picker")
  }

  /// The Before Trilogy, every film logged: finished, and reviewable.
  @MainActor
  static func finishedTrilogy() async throws -> (Journal, UUID) {
    let journal = try Journal(location: .inMemory)
    let poster = try sampleCover("trilogy", width: 400, height: 600)
    await prefetchCollectionCover(poster)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .filmSeries, title: "The Before Trilogy", sourceID: "wikidata:Q1",
        slots: ["Before Sunrise", "Before Sunset", "Before Midnight"].enumerated().map {
          CollectionSlot(
            id: "before:\($0)", title: $1, mediaType: .film, durationMinutes: 105,
            coverURL: poster)
        }, coverURL: poster))
    for slot in try #require(try journal.collection(id)).slots { try journal.logSlot(slot.id) }
    return (journal, id)
  }

  /// A finished collection before its review (the button in the header) and after (the gold
  /// frame, "Your review"), with the review open beside the wall.
  @Test func collectionReview() async throws {
    let (journal, id) = try await Self.finishedTrilogy()
    try await renderPNG(
      WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
      size: CGSize(width: 1100, height: 520), name: "collection-review-before")
    try journal.saveReview(
      CollectionReview(
        rating: 5, takeaways: ["Time is the third character."],
        text: "Talk as plot, nine years apart each time."), of: id)
    let wall = try #require(try journal.collection(id))
    try await renderPNG(
      HStack(spacing: 0) {
        WallView(journal: journal, collectionID: id, place: WallPlace(), close: {})
        CollectionReviewPane(journal: journal, wall: wall, close: {}).paneChrome()
          .frame(width: Theme.paneWidth)
      }
      .background(Theme.background),
      size: CGSize(width: 1300, height: 620), name: "collection-review-after")
    try await renderPNG(
      overviewPage(journal), size: CGSize(width: 900, height: 260),
      name: "collection-review-overview")
  }

  /// Settings on a Mac (the ⌘, window).
  @Test func settings() async throws {
    let journal = try await sampleJournal()
    try await renderPNG(
      SettingsView(journal: journal), size: CGSize(width: 480, height: 760), name: "settings")
  }

  /// Another language chosen: "Quit and reopen mull…" and, on a Mac, a Quit button.
  @Test func settingsLanguageChanged() async throws {
    let journal = try await sampleJournal()
    try await renderPNG(
      SettingsView(journal: journal, openedIn: .german), size: CGSize(width: 480, height: 760),
      name: "settings-language-changed")
  }

  /// The first-launch price screen.
  @Test func priceScreen() async throws {
    try await renderPNG(
      PriceScreen {}.frame(width: 460), size: CGSize(width: 460, height: 400),
      name: "price-screen")
  }

  /// A first launch: no collections, no examples, just the line.
  @Test func collectionsEmpty() async throws {
    let journal = try Journal(location: .inMemory)
    try await renderPNG(
      overviewPage(journal), size: CGSize(width: 900, height: 200), name: "collections-empty")
  }

  /// A first launch: "Want to" is there, empty, under the line saying what to do first.
  @Test func collectionsEmptyWithWantTo() async throws {
    let journal = try Journal(location: .inMemory)
    try journal.ensureWantTo()
    try await renderPNG(
      overviewPage(journal), size: CGSize(width: 900, height: 320),
      name: "collections-empty-want-to")
  }

  /// "Want to", mixed media: two of six logged, a whole show selected (its pane offers its
  /// episodes, not "Finished").
  @MainActor
  static func wantTo() async throws -> (Journal, UUID, UUID) {
    let journal = try await sampleJournal()
    let book = try sampleCover("book", width: 400, height: 600)
    let poster = try sampleCover("series-poster", width: 400, height: 600)
    let art = try sampleCover("podcast", width: 600, height: 600)
    let hits = [
      Candidate(
        title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: book,
        sourceURL: nil, externalID: "openlibrary:/works/OL893415W"),
      Candidate(
        title: "Heat", creator: "Michael Mann", mediaType: .film, year: 1995, coverURL: nil,
        sourceURL: nil, externalID: "wikidata:Q470829", durationMinutes: 170),
      Candidate(
        title: "Severance", creator: nil, mediaType: .series, year: 2022, coverURL: poster,
        sourceURL: nil, externalID: "tvmaze:44933", network: "Apple TV+"),
      Candidate(
        title: "Tesla", creator: "Acquired", mediaType: .podcastEpisode, year: 2018,
        coverURL: art, sourceURL: nil, externalID: "guid:tesla", durationMinutes: 180),
      Candidate(
        title: "The Dispossessed", creator: "Ursula K. Le Guin", mediaType: .book, year: 1974,
        coverURL: book, sourceURL: nil, externalID: "openlibrary:/works/OL59863W"),
      Candidate(
        title: "How Great Things Get Done", creator: "Bent Flyvbjerg", mediaType: .book,
        year: 2023, coverURL: nil, sourceURL: nil, externalID: "openlibrary:/works/OL1W"),
    ]
    for hit in hits { try journal.addToWantTo(hit) }
    await CoverStore.shared.prefetch([book, poster, art])
    _ = try journal.logItem(hits[0])
    _ = try journal.logItem(hits[3])
    let id = try journal.ensureWantTo()
    let show = try #require(try journal.collection(id)?.slots[2].id)
    return (journal, id, show)
  }

  @Test func wantToWall() async throws {
    let (journal, id, show) = try await Self.wantTo()
    try await renderPNG(
      WallView(journal: journal, collectionID: id, place: WallPlace(selected: show), close: {}),
      size: CGSize(width: 1300, height: 700), name: "want-to-wall")
  }

  @Test func wantToOverview() async throws {
    let (journal, _, _) = try await Self.wantTo()
    try await renderPNG(
      overviewPage(journal), size: CGSize(width: 900, height: 360), name: "want-to-overview")
  }

  /// Hand-made collections on the overview: a new empty one (gold, no cover), one mostly books
  /// (book colour), and one evenly mixed (gold).
  @Test func handMadeOverview() async throws {
    let (journal, _, _) = try await Self.wantTo()
    try journal.newCollection(named: "Desert island")
    let books = try journal.newCollection(named: "Slow reads")
    let mixed = try journal.newCollection(named: "Heat and sand")
    let dune = Candidate(
      title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: nil,
      sourceURL: nil, externalID: "openlibrary:/works/OL893415W")
    let heat = Candidate(
      title: "Heat", creator: "Michael Mann", mediaType: .film, year: 1995, coverURL: nil,
      sourceURL: nil, externalID: "wikidata:Q470829", durationMinutes: 170)
    let dispossessed = Candidate(
      title: "The Dispossessed", creator: "Ursula K. Le Guin", mediaType: .book, year: 1974,
      coverURL: nil, sourceURL: nil, externalID: "openlibrary:/works/OL59863W")
    for hit in [dune, dispossessed, heat] { try journal.addSlot(hit, to: books) }
    for hit in [dune, heat] { try journal.addSlot(hit, to: mixed) }
    UserDefaults.standard.set(true, forKey: OverviewSettings.showsGridKey)
    defer { UserDefaults.standard.removeObject(forKey: OverviewSettings.showsGridKey) }
    try await renderPNG(
      overviewPage(journal), size: CGSize(width: 900, height: 700), name: "hand-made-overview")
  }

  /// The App Store screenshots, in the size App Store Connect asks of this device (iPhone 6.9",
  /// iPad 13", Mac 16:10), from the screenshot journal: the Library, an entry's page, the
  /// collections, a wall and Stats. scripts/screenshots.sh runs it per device and language.
  @Test func appStoreScreenshots() async throws {
    // Public-domain works with their real covers (`screenshotJournal()`).
    let journal = try await screenshotJournal()
    let id = try #require(try journal.collections().first { $0.title == "Moby-Dick, Read Aloud" })
      .id
    let entry = try #require(try journal.items().first { $0.title == "A Trip to the Moon" })
    #if os(macOS)
      let (device, size) = ("mac", CGSize(width: 1440, height: 900))
    #else
      let (device, size) =
        UIDevice.current.userInterfaceIdiom == .pad
        ? ("ipad", CGSize(width: 1032, height: 1376)) : ("iphone", CGSize(width: 440, height: 956))
    #endif
    let wall = Navigation(tab: .collections)
    wall.openWall = id
    let screens: [(String, Navigation)] = [
      ("1-library", Navigation(tab: .library)),
      ("2-entry", Navigation(tab: .library, selection: entry.id)),
      ("3-collections", Navigation(tab: .collections)),
      ("4-wall", wall),
      ("5-stats", Navigation(tab: .stats)),
    ]
    for (name, navigation) in screens {
      try await renderPNG(
        ContentView(journal: journal, lookup: Lookup(sources: []), navigation: navigation),
        size: size, name: "screenshot-\(device)-\(name)")
    }
  }

  /// A podcast's wall: some episodes lit, one saved for later, one selected.
  @MainActor
  static func wall() async throws -> (Journal, UUID, UUID) {
    let journal = try await sampleJournal()
    let art = try sampleCover("podcast", width: 600, height: 600)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes:1050462261",
        slots: (1...150).map {
          CollectionSlot(
            // One long title: it stays on one line on the cover, cut short.
            id: "guid:\($0)",
            title: $0 == 3 ? "The Complete History and Strategy of Nintendo" : "Episode \($0)",
            mediaType: .podcastEpisode,
            year: 2015 + $0 / 20, number: 151 - $0, durationMinutes: 60 + $0 % 4 * 30,
            // A few episodes without artwork: the plain square in the collection's colour.
            coverURL: $0 % 7 == 0 ? nil : art)
        }, coverURL: art))
    await prefetchCollectionCover(art)
    let slots = try #require(try journal.collection(id)).slots
    for index in [0, 1, 2, 3, 5, 8, 13, 21, 34] { try journal.logSlot(slots[index].id) }
    // A takeaway on two of them: the gold frame.
    for index in [1, 8] {
      let entry = try #require(try journal.collection(id)?.slots[index].entryID)
      var reflection = try journal.savedReflection(for: entry)
      reflection.fields[0].answer = "Worth keeping."
      reflection.rating = index == 1 ? 5 : 3
      try journal.saveReflection(reflection, for: entry)
    }
    try journal.saveForLater(try #require(try journal.collection(id)?.slots[34].entryID))
    return (journal, id, slots[40].id)
  }

  @Test func wall() async throws {
    let (journal, id, selected) = try await Self.wall()
    try await renderPNG(
      WallView(
        journal: journal, collectionID: id, place: WallPlace(selected: selected),
        close: {}),
      size: CGSize(width: 1300, height: 820), name: "wall")
  }

  /// A collection's own questions, being edited.
  @Test func collectionQuestions() async throws {
    let (journal, id, _) = try await Self.wall()
    try journal.setQuestions(["What would I steal?", "Who else does this?"], of: id)
    let wall = try #require(try journal.collection(id))
    try await renderPNG(
      CollectionQuestionsSheet(journal: journal, wall: wall, close: {}),
      size: CGSize(width: 480, height: 400), name: "collection-questions")
  }

  /// A logged slot's pane, opened from its wall: held "Remove from collection" as on a grey one.
  @Test func wallLoggedSlotPane() async throws {
    let (journal, id, _) = try await Self.wall()
    let entry = try #require(try journal.collection(id)?.slots[1].entryID)
    let item = try #require(try journal.item(entry))
    try await renderPNG(
      ReflectionPane(
        journal: journal, item: item, collectionID: id, removeFromCollection: {}, close: {}),
      size: CGSize(width: 480, height: 1300), name: "wall-logged-slot-pane")
  }

  /// "Differentiate without colour": logged slots carry a check too.
  @Test func wallWithoutColour() async throws {
    let (journal, id, _) = try await Self.wall()
    try await renderPNG(
      WallView(journal: journal, collectionID: id, place: WallPlace(), close: {})
        .environment(\.marksLitWithoutColour, true),
      size: CGSize(width: 1250, height: 820), name: "wall-without-colour")
  }

  /// No panel open: the cards start under the field, at the left edge, whatever the width.
  @Test func wallWithoutPane() async throws {
    let (journal, id, _) = try await Self.wall()
    try await renderPNG(
      WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
      size: CGSize(width: 1250, height: 820), name: "wall-without-pane")
  }

  /// The wall as a list, sorted by rating: rated episodes first, then the rest in order.
  @Test func wallList() async throws {
    let (journal, id, selected) = try await Self.wall()
    try journal.setLayout(.list, of: id)
    try journal.setSort(.rating, of: id)
    try await renderPNG(
      WallView(
        journal: journal, collectionID: id, place: WallPlace(selected: selected),
        close: {}),
      size: CGSize(width: 1300, height: 820), name: "wall-list")
  }

  /// A lit slot's panel: its entry's reflection beside the wall.
  @Test func wallWithALitSlot() async throws {
    let (journal, id, _) = try await Self.wall()
    let lit = try #require(try journal.collection(id)?.slots[1].id)
    try await renderPNG(
      WallView(
        journal: journal, collectionID: id, place: WallPlace(selected: lit), close: {}),
      size: CGSize(width: 1300, height: 820), name: "wall-lit-panel")
  }

  /// A TV wall: the show's poster on every slot, its season and episode written on it.
  @Test func tvWall() async throws {
    let journal = try await sampleJournal()
    let poster = try sampleCover("poster", width: 400, height: 600)
    let id = try journal.addCollection(
      FoundCollection(
        kind: .series, title: "The Office", sourceID: "tvmaze:526",
        slots: (1...40).map {
          CollectionSlot(
            id: "tvmaze-episode:\($0)", title: "Episode \($0)", mediaType: .series,
            place: CollectionSlot.place(
              of: EpisodePlace(season: 1 + $0 / 20, episode: 1 + $0 % 20)),
            durationMinutes: 22, coverURL: poster)
        }))
    await CoverStore.shared.prefetch([poster])
    let slots = try #require(try journal.collection(id)).slots
    for index in 0..<6 { try journal.logSlot(slots[index].id) }
    try await renderPNG(
      WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
      size: CGSize(width: 1100, height: 760), name: "tv-wall")
  }

  /// An author's wall: books have no number, so only their titles and stars are on the covers.
  @Test func bookWall() async throws {
    let (journal, id) = try await Self.bookWall()
    try await renderPNG(
      WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
      size: CGSize(width: 1100, height: 600), name: "book-wall")
  }

  @MainActor
  static func bookWall() async throws -> (Journal, UUID) {
    let journal = try await sampleJournal()
    let cover = try sampleCover("book", width: 400, height: 600)
    let titles = [
      "The Left Hand of Darkness", "The Dispossessed", "A Wizard of Earthsea",
      "The Lathe of Heaven", "Always Coming Home", "The Word for World Is Forest", "Tehanu",
      "Lavinia",
    ]
    let id = try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Ursula K. Le Guin", sourceID: "wikidata:Q181659",
        slots: titles.enumerated().map { index, title in
          CollectionSlot(
            id: "book:\(index)", title: title, mediaType: .book, year: 1966 + index * 4,
            coverURL: index % 3 == 2 ? nil : cover)
        }))
    await CoverStore.shared.prefetch([cover])
    let slots = try #require(try journal.collection(id)).slots
    for index in [0, 1, 2, 5] { try journal.logSlot(slots[index].id) }
    for index in [0, 5] {
      let entry = try #require(try journal.collection(id)?.slots[index].entryID)
      var reflection = try journal.savedReflection(for: entry)
      reflection.rating = index == 0 ? 5 : 2
      try journal.saveReflection(reflection, for: entry)
    }
    return (journal, id)
  }

  /// A collection with `lit` of its 10 hour-long slots logged, its own cover `cover`.
  static func headerWall(
    _ journal: Journal, title: String, lit: Int, cover: URL?
  ) throws -> UUID {
    let id = try journal.addCollection(
      FoundCollection(
        kind: .bookSeries, title: title, sourceID: "wikidata:\(title)",
        slots: (1...10).map {
          CollectionSlot(
            id: "\(title) \($0)", title: "\(title), book \($0)", mediaType: .book,
            place: Double($0),
            durationMinutes: 60)
        }, coverURL: cover))
    let slots = try #require(try journal.collection(id)).slots
    for slot in slots.prefix(lit) { try journal.logSlot(slot.id) }
    return id
  }

  /// Wall headers: the collection's cover black and white at 0 %, colour risen from the top at
  /// 40 % and full at 100 %; without a cover, a plain square with the colour rising.
  @Test func wallHeaders() async throws {
    let journal = try await sampleJournal()
    let poster = try sampleCover("series-poster", width: 400, height: 600)
    await prefetchCollectionCover(poster)
    let walls = try [
      Self.headerWall(journal, title: "Not started", lit: 0, cover: poster),
      Self.headerWall(journal, title: "Four of ten", lit: 4, cover: poster),
      Self.headerWall(journal, title: "Every one", lit: 10, cover: poster),
      Self.headerWall(journal, title: "Without a cover", lit: 4, cover: nil),
    ]
    try await renderPNG(
      VStack(spacing: 0) {
        ForEach(walls, id: \.self) { id in
          WallView(journal: journal, collectionID: id, place: WallPlace(), close: {})
            .frame(height: 260).clipped()
        }
      },
      size: CGSize(width: 1100, height: 1040), name: "wall-headers")
  }

  /// Credits for pictures from free sources: a director's wall with a Commons portrait, and a
  /// voice with one (the small "View on Wikimedia Commons" line).
  @Test func coverCredits() async throws {
    let journal = try await sampleJournal()
    let portrait = URL(
      string: "https://commons.wikimedia.org/wiki/Special:FilePath/Denis_Villeneuve.jpg")
    let wall = try journal.addCollection(
      FoundCollection(
        kind: .director, title: "Denis Villeneuve", sourceID: "wikidata:Q22350",
        slots: ["Arrival", "Sicario", "Prisoners"].map {
          CollectionSlot(id: $0, title: $0, mediaType: .film, durationMinutes: 120)
        }, coverURL: portrait))
    _ = try journal.logItem(
      Candidate(
        title: "Arrival", creator: "Denis Villeneuve", mediaType: .film, year: 2016,
        coverURL: nil, sourceURL: nil, externalID: nil))
    try journal.keepFoundPicture(portrait, ofVoice: "Denis Villeneuve")
    let person = try #require(try journal.people().first { $0.name == "Denis Villeneuve" })
    try await renderPNG(
      HStack(alignment: .top, spacing: 0) {
        WallView(journal: journal, collectionID: wall, place: WallPlace(), close: {})
          .frame(width: 700, height: 360).clipped()
        PersonPane(journal: journal, person: person, rename: { _ in }, close: {})
          .frame(width: 430, height: 360).clipped()
      },
      size: CGSize(width: 1130, height: 360), name: "cover-credits")
  }

  /// ⌘+ at its largest: the wall and the Collections overview grow without breaking.
  @Test func wallZoomed() async throws {
    let (journal, id, selected) = try await Self.wall()
    UserDefaults.standard.set(Zoom.range.upperBound, forKey: Zoom.key)
    defer { UserDefaults.standard.removeObject(forKey: Zoom.key) }
    try await renderPNG(
      WallView(
        journal: journal, collectionID: id, place: WallPlace(selected: selected),
        close: {}),
      size: CGSize(width: 1100, height: 760), name: "wall-zoomed")
  }

  /// ⌘− at its smallest.
  @Test func wallZoomedOut() async throws {
    let (journal, id, selected) = try await Self.wall()
    UserDefaults.standard.set(Zoom.range.lowerBound, forKey: Zoom.key)
    defer { UserDefaults.standard.removeObject(forKey: Zoom.key) }
    try await renderPNG(
      WallView(
        journal: journal, collectionID: id, place: WallPlace(selected: selected),
        close: {}),
      size: CGSize(width: 1100, height: 760), name: "wall-zoomed-out")
  }

  @Test func collectionsZoomed() async throws {
    let journal = try await Self.overview()
    UserDefaults.standard.set(Zoom.range.upperBound, forKey: Zoom.key)
    defer { UserDefaults.standard.removeObject(forKey: Zoom.key) }
    try await renderPNG(
      overviewPage(journal), size: CGSize(width: 1100, height: 760), name: "collections-zoomed")
  }

  @Test func stats() async throws {
    let journal = try await sampleJournal()
    try await renderPNG(
      ScrollView { StatsView(journal: journal, openPerson: { _ in }).padding(40) },
      size: CGSize(width: 1280, height: 900), name: "stats")
  }

  @Test func pane() async throws {
    let journal = try await sampleJournal()
    let item = try #require(try journal.items().first)
    try await renderPNG(
      ReflectionPane(journal: journal, item: item, close: {}),
      size: CGSize(width: 430, height: 820), name: "pane")
  }

  @Test func articlePane() async throws {
    let journal = try await sampleJournal()
    let item = try journal.logItem(
      Candidate(
        title: "How to Do Great Work", creator: "Paul Graham", mediaType: .article, year: 2023,
        coverURL: nil, sourceURL: URL(string: "https://www.paulgraham.com/greatwork.html"),
        externalID: nil, wordCount: 11_000))
    try await renderPNG(
      ReflectionPane(journal: journal, item: item, close: {}),
      size: CGSize(width: 430, height: 560), name: "article-pane")
  }

  /// A wide article picture stays inside its square instead of running under the title.
  @Test func articlePaneWideCover() async throws {
    let journal = try await sampleJournal()
    let cover = try sampleCover("wide-article", width: 1200, height: 630)
    await CoverStore.shared.prefetch([cover])
    let item = try journal.logItem(
      Candidate(
        title: "Testing The Multiple Stage Fallacy", creator: "Scott Alexander",
        mediaType: .article, year: 2023, coverURL: cover,
        sourceURL: URL(string: "https://www.astralcodexten.com/p/testing"), externalID: nil,
        wordCount: 3_572))
    try await renderPNG(
      ReflectionPane(journal: journal, item: item, close: {}),
      size: CGSize(width: 430, height: 400), name: "article-pane-wide-cover")
  }

  @Test func colourPalette() async throws {
    let journal = try await sampleJournal()
    try journal.setColour(of: .book, to: 0x5BB8B2)
    try await renderPNG(
      ColourPalette(journal: journal, medium: .book), size: CGSize(width: 200, height: 130),
      name: "colour-palette")
  }

  @Test func templates() async throws {
    let journal = try await sampleJournal()
    try await renderPNG(
      TemplatesView(journal: journal, close: {}), size: CGSize(width: 900, height: 1300),
      name: "templates")
  }

  @Test func seriesPane() async throws {
    let journal = try await sampleJournal()
    let item = try #require(try journal.items().first { $0.mediaType == .series })
    try await renderPNG(
      ReflectionPane(journal: journal, item: item, close: {}),
      size: CGSize(width: 430, height: 820), name: "series-pane")
  }

  @Test func episodePicker() async throws {
    let journal = try await sampleJournal()
    try await renderPNG(
      ShowSheet(
        journal: journal, show: sampleShow, episodes: sampleEpisodes, collect: { _ in },
        logged: { _ in }, cancel: {}),
      size: CGSize(width: 380, height: 460), name: "episode-picker")
  }

  @Test func podcastShowSheet() async throws {
    let journal = try await sampleJournal()
    let show = Candidate(
      title: "HPMOR Audiobook", creator: "HPMOR Audiobook", mediaType: .podcastEpisode,
      year: 2019, coverURL: nil, sourceURL: nil, externalID: "itunes-show:1",
      isPodcastShow: true, episodeCount: 3, host: "Jack Voraces")
    let episodes = (1...3).map {
      PodcastEpisode(
        guid: "g\($0)", title: "Chapter \($0)", published: nil, durationMinutes: 20 + $0,
        url: nil, externalID: nil)
    }
    try await renderPNG(
      ShowSheet(
        journal: journal, show: show,
        podcastEpisodes: PodcastShowEpisodes(episodes: episodes, totalCount: 3),
        logged: { _ in }, cancel: {}),
      size: CGSize(width: 380, height: 460), name: "podcast-show-sheet")
  }

  @Test func episodePane() async throws {
    let journal = try await sampleJournal()
    let item = try #require(try journal.items().first { $0.episode != nil })
    try await renderPNG(
      ReflectionPane(journal: journal, item: item, close: {}),
      size: CGSize(width: 430, height: 620), name: "episode-pane")
  }

  @Test func typedEpisodePane() async throws {
    let journal = try await sampleJournal()
    let item = try journal.logItem(title: "The one with the cave", mediaType: .series)
    try await renderPNG(
      ReflectionPane(journal: journal, item: item, close: {}),
      size: CGSize(width: 430, height: 520), name: "typed-episode-pane")
  }

  @Test func showPage() async throws {
    let journal = try await sampleJournal()
    let hotGirl = try journal.logEpisode(sampleEpisodes[5], of: sampleShow)
    var rated = try journal.savedReflection(for: hotGirl.id)
    rated.rating = 4
    try journal.saveReflection(rated, for: hotGirl.id)
    let person = try #require(try journal.people().first { $0.name == "The Office" })
    try await renderPNG(
      PersonPane(journal: journal, person: person, rename: { _ in }, close: {}),
      size: CGSize(width: 430, height: 520), name: "show-page")
  }

  /// Pictures for the sample's voices: a photo for the first, artwork for the podcasts, a
  /// poster for the shows; the rest keep their initials.
  @MainActor
  static func giveVoicesPictures(_ journal: Journal) async throws {
    let photo = try sampleCover("voice-photo", width: 300, height: 400)
    let art = try sampleCover("voice-art", width: 500, height: 500)
    await prefetchCollectionCover(photo)
    await prefetchCollectionCover(art)
    let people = try journal.people()
    for (index, person) in people.enumerated() {
      let picture: URL? =
        person.isShow ? art : index == 0 || person.kind == .director ? photo : nil
      try journal.keepFoundPicture(picture, ofVoice: person.name)
    }
  }

  /// Voices with photos, artwork and initials.
  @Test func voices() async throws {
    let journal = try await sampleJournal()
    try await Self.giveVoicesPictures(journal)
    try await renderPNG(
      ScrollView {
        PeopleView(journal: journal, columns: 4, selection: .constant(nil)).padding(30)
      }
      .background(Theme.background).foregroundStyle(Theme.ink),
      size: CGSize(width: 900, height: 600), name: "voices")
  }

  @Test func voicePage() async throws {
    let journal = try await sampleJournal()
    _ = try journal.logItem(
      Candidate(
        title: "Arrival", creator: "Denis Villeneuve", mediaType: .film, year: 2016,
        coverURL: nil, sourceURL: nil, externalID: nil))
    let arrival = try #require(try journal.items().first { $0.title == "Arrival" })
    var rated = try journal.savedReflection(for: arrival.id)
    rated.rating = 5
    try journal.saveReflection(rated, for: arrival.id)
    try journal.saveVoiceNote(
      of: "Denis Villeneuve", text: "Scale that never drowns the faces. Slow on purpose.")
    try journal.renameVoiceNoteHeading(of: "Denis Villeneuve", to: "On Villeneuve")
    try await Self.giveVoicesPictures(journal)
    let person = try #require(try journal.people().first { $0.name == "Denis Villeneuve" })
    try await renderPNG(
      PersonPane(journal: journal, person: person, rename: { _ in }, close: {}),
      size: CGSize(width: 430, height: 720), name: "voice-page")
  }

  @Test func podcastShowPage() async throws {
    let journal = try await sampleJournal()
    let person = try #require(try journal.people().first { $0.name == "Acquired" })
    try await renderPNG(
      PersonPane(journal: journal, person: person, rename: { _ in }, close: {}),
      size: CGSize(width: 430, height: 520), name: "podcast-show-page")
  }

  #if os(macOS)
    /// The Safari popover, from its real HTML/JS/CSS, with a stand-in `browser` API that answers
    /// like the extension would (a YouTube page with one takeaway written).
    @Test func safariPopover() async throws {
      let resources = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../Sources/SafariExtension/Resources").standardized
      try await renderPopover(
        resources: resources,
        reply: """
          {"page":{"title":"Steve Jobs' 2005 Stanford Commencement Address","creator":"Stanford",
          "mediaType":"video"},"reflection":{"rating":4,"tags":[],"fields":[
          {"id":"1","kind":"takeaway","answer":"Connect the dots looking back.","hold":true,
          "placeholder":{"key":"placeholder_takeaway","args":["1"]}},
          {"id":"2","kind":"takeaway","answer":"","hold":false,
          "placeholder":{"key":"placeholder_takeaway","args":["2"]}},
          {"id":"3","kind":"takeaway","answer":"","hold":false,
          "placeholder":{"key":"placeholder_takeaway","args":["3"]}},
          {"id":"4","kind":"connection","answer":"","hold":false,
          "placeholder":{"key":"placeholder_connection","args":[]}}]},
          "types":["article","video","podcastEpisode","book","film","series"],"typeEditable":true,"showsPlace":false}
          """,
        name: "safari-popover")
    }

    /// An Apple TV show page: the next episode, with its place editable.
    @Test func safariEpisodePopover() async throws {
      let resources = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../Sources/SafariExtension/Resources").standardized
      try await renderPopover(
        resources: resources,
        reply: """
          {"page":{"title":"Half Loop","creator":"Severance","mediaType":"series",
          "show":"Severance","season":1,"episode":2},"reflection":{"tags":[],"fields":[
          {"id":"1","kind":"takeaway","prompt":"What stayed with you?","answer":"","hold":false,
          "placeholder":{"key":"placeholder_takeaway","args":["1"]}}]},
          "types":["article","video","podcastEpisode","book","film","series"],"typeEditable":true,"showsPlace":true}
          """,
        name: "safari-episode-popover")
    }
  #endif

  // iPhone screens: run with scripts/render.sh --iphone. 402 × 874 pt is an iPhone 18 Pro.
  #if os(iOS)
    static let iPhone = CGSize(width: 402, height: 874)

    /// The header on iPhone at 40 %: cover, name and progress side by side.
    @Test func iphoneWallHeader() async throws {
      let journal = try await sampleJournal()
      let poster = try sampleCover("series-poster", width: 400, height: 600)
      await prefetchCollectionCover(poster)
      let id = try RenderTests.headerWall(
        journal, title: "Keeper of the Lost Cities", lit: 4, cover: poster)
      try await renderPNG(
        WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
        size: Self.iPhone, name: "iphone-wall-header")
    }

    @Test func iphoneCollections() async throws {
      let journal = try await RenderTests.overview()
      try await renderPNG(
        ScrollView {
          CollectionsView(
            journal: journal, collector: Collector(journal: journal), onlyFinished: .constant(false)
          )
          .padding(18)
        }
        .background(Theme.background).foregroundStyle(Theme.ink),
        size: Self.iPhone, name: "iphone-collections")
    }

    /// Choosing a collection's cover on iPhone.
    @Test func iphoneCoverPicker() async throws {
      let (journal, id, _) = try await RenderTests.pickerJournal()
      try await renderPNG(
        CoverPicker(journal: journal, target: .collection(id), close: {}),
        size: CGSize(width: 402, height: 520), name: "iphone-cover-picker")
    }

    @Test func iphoneWall() async throws {
      let (journal, id, _) = try await RenderTests.wall()
      try await renderPNG(
        WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
        size: Self.iPhone,
        name: "iphone-wall")
    }

    /// The wall as a list on iPhone, sorted by date logged; and with Display Zoom (320 pt).
    @Test func iphoneWallList() async throws {
      try await wallList(size: Self.iPhone, name: "iphone-wall-list")
    }

    @Test func iphoneWallListZoomed() async throws {
      try await wallList(size: Self.zoomed, name: "iphone-wall-list-zoomed")
    }

    private func wallList(size: CGSize, name: String) async throws {
      let (journal, id, _) = try await RenderTests.wall()
      try journal.setLayout(.list, of: id)
      try journal.setSort(.dateLogged, of: id)
      try await renderPNG(
        WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
        size: size, name: name)
    }

    /// The wall with Display Zoom (320 pt wide): still three cards per row, titles inside them.
    @Test func iphoneWallZoomed() async throws {
      let (journal, id, _) = try await RenderTests.wall()
      try await renderPNG(
        WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
        size: CGSize(width: 320, height: 693), name: "iphone-wall-zoomed")
    }

    /// Books on iPhone: no numbers, titles and stars on the covers.
    @Test func iphoneBookWall() async throws {
      let (journal, id) = try await RenderTests.bookWall()
      try await renderPNG(
        WallView(journal: journal, collectionID: id, place: WallPlace(), close: {}),
        size: Self.iPhone, name: "iphone-book-wall")
    }

    /// A grey slot's panel as the iPhone shows it, in a sheet over the wall.
    @Test func iphoneSlotPane() async throws {
      let (journal, id, selected) = try await RenderTests.wall()
      let slot = try #require(try journal.collection(id)?.slots.first { $0.id == selected })
      try await renderPNG(
        SlotPane(
          slot: slot, colour: Theme.colour(for: .podcastEpisode), finish: {}, remove: {}, close: {}),
        size: CGSize(width: 402, height: 500), name: "iphone-slot-pane")
    }

    @Test func iphoneLibrary() async throws {
      let journal = try await sampleJournal()
      try await renderPNG(
        ContentView(journal: journal, lookup: Lookup(sources: [])), size: Self.iPhone,
        name: "iphone-library")
    }

    /// The largest text mull follows (`Theme.largestText`): the Library, a pane and a wall still
    /// fit.
    @Test func iphoneLargeText() async throws {
      let journal = try await sampleJournal()
      let item = try #require(try journal.items().first)
      let (wallJournal, id, _) = try await Self.wall()
      try await renderPNG(
        ContentView(journal: journal, lookup: Lookup(sources: []))
          .environment(\.dynamicTypeSize, .xxLarge),
        size: Self.iPhone, name: "iphone-large-text-library")
      try await renderPNG(
        ReflectionPane(journal: journal, item: item, close: {})
          .environment(\.dynamicTypeSize, .xxLarge),
        size: Self.iPhone, name: "iphone-large-text-pane")
      try await renderPNG(
        WallView(journal: wallJournal, collectionID: id, place: WallPlace(), close: {})
          .environment(\.dynamicTypeSize, .xxLarge),
        size: Self.iPhone, name: "iphone-large-text-wall")
    }

    /// An iPhone with Display Zoom (320 pt wide): nothing runs off the screen.
    @Test func iphoneLibraryZoomed() async throws {
      let journal = try await sampleJournal()
      try await renderPNG(
        ContentView(journal: journal, lookup: Lookup(sources: [])),
        size: CGSize(width: 320, height: 693), name: "iphone-library-zoomed")
    }

    /// The reading-speed test on a zoomed iPhone (320 pt): its explanation wraps inside the screen.
    @Test func iphoneReadingTestZoomed() async throws {
      let journal = try Journal(location: .inMemory)
      try await renderPNG(
        ReadingTestView(journal: journal, close: {}), size: CGSize(width: 320, height: 693),
        name: "iphone-reading-test-zoomed")
    }

    // Every iPhone screen at 320 pt (Display Zoom): nothing may run off the right edge.
    static let zoomed = CGSize(width: 320, height: 693)

    @Test func iphoneLibraryWithSavedForLaterZoomed() async throws {
      let journal = try await sampleJournal()
      for item in try journal.items().prefix(4) { try journal.saveForLater(item.id) }
      try await renderPNG(
        ContentView(journal: journal, lookup: Lookup(sources: [])), size: Self.zoomed,
        name: "iphone-library-later-zoomed")
    }

    @Test func iphoneMediumChipsZoomed() async throws {
      try await renderPNG(
        MediumChips(
          media: [nil, .book, .film, .series, .podcastEpisode, .video], medium: .constant(nil)
        )
        .padding(.horizontal, 18).background(Theme.surface),
        size: CGSize(width: 320, height: 160), name: "iphone-medium-chips-zoomed")
    }

    @Test func iphonePaneZoomed() async throws {
      let journal = try await sampleJournal()
      let item = try #require(try journal.items().first)
      try journal.saveForLater(item.id)
      try await renderPNG(
        ReflectionPane(journal: journal, item: item, close: {}), size: Self.zoomed,
        name: "iphone-pane-zoomed")
    }

    @Test func iphoneVoicesZoomed() async throws {
      let journal = try await sampleJournal()
      try await renderPNG(
        ScrollView {
          PeopleView(journal: journal, columns: 1, selection: .constant(nil)).padding(18)
        },
        size: Self.zoomed, name: "iphone-voices-zoomed")
    }

    @Test func iphoneStatsZoomed() async throws {
      let journal = try await sampleJournal()
      try await renderPNG(
        ScrollView { StatsView(journal: journal, openPerson: { _ in }).padding(18) },
        size: Self.zoomed, name: "iphone-stats-zoomed")
    }

    @Test func iphoneTemplatesZoomed() async throws {
      let journal = try await sampleJournal()
      try await renderPNG(
        TemplatesView(journal: journal, close: {}), size: Self.zoomed,
        name: "iphone-templates-zoomed")
    }

    @Test func iphoneSettingsZoomed() async throws {
      let journal = try await sampleJournal()
      try await renderPNG(
        SettingsView(journal: journal), size: Self.zoomed,
        name: "iphone-settings-zoomed")
    }

    @Test func iphoneSettingsLanguageChanged() async throws {
      let journal = try await sampleJournal()
      try await renderPNG(
        SettingsView(journal: journal, openedIn: .german), size: Self.iPhone,
        name: "iphone-settings-language-changed")
    }

    @Test func iphonePane() async throws {
      let journal = try await sampleJournal()
      let item = try #require(try journal.items().first)
      try await renderPNG(
        ReflectionPane(journal: journal, item: item, close: {}), size: Self.iPhone,
        name: "iphone-pane")
    }

    @Test func iphonePeople() async throws {
      let journal = try await sampleJournal()
      try await RenderTests.giveVoicesPictures(journal)
      try await renderPNG(
        ScrollView {
          PeopleView(journal: journal, columns: 2, selection: .constant(nil)).padding(18)
        },
        size: Self.iPhone, name: "iphone-people")
    }

    @Test func iphoneStats() async throws {
      let journal = try await sampleJournal()
      try await renderPNG(
        ScrollView { StatsView(journal: journal, openPerson: { _ in }).padding(18) },
        size: Self.iPhone, name: "iphone-stats")
    }
  #endif
}
