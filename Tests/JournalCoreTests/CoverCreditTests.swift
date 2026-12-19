import Foundation
import Testing

@testable import JournalCore

/// Apple lets apps show iTunes artwork only to promote the store item, next to a link to it;
/// TVmaze asks for a link back. Each entry says whose cover it shows and where to link.
@MainActor
@Suite struct CoverCreditTests {
  private let appleArt = URL(string: "https://is1-ssl.mzstatic.com/image/thumb/a/600x600bb.jpg")

  private func log(
    _ type: MediaType, cover: URL?, source: URL?, in journal: Journal
  ) throws -> LoggedItem {
    try journal.logItem(
      Candidate(
        title: "Something", creator: "Someone", mediaType: type, year: nil, coverURL: cover,
        sourceURL: source, externalID: nil))
  }

  @Test func appleCoversLinkToTheirStore() throws {
    let journal = try makeJournal()
    let podcasts = URL(string: "https://podcasts.apple.com/us/podcast/tesla/id1?i=2")!
    let movie = URL(string: "https://itunes.apple.com/us/movie/dune-part-two/id3")!

    let episode = try log(.podcastEpisode, cover: appleArt, source: podcasts, in: journal)
    let film = try log(.film, cover: appleArt, source: movie, in: journal)

    #expect(episode.coverCredit == CoverCredit(source: .applePodcasts, url: podcasts))
    #expect(film.coverCredit == CoverCredit(source: .appleTV, url: movie))
  }

  @Test func tvmazeCoversLinkBackToTVmaze() throws {
    let journal = try makeJournal()
    let page = URL(string: "https://www.tvmaze.com/shows/526/the-office")!
    let series = try journal.logEpisode(
      TVEpisode(
        id: 1, place: EpisodePlace(season: 1, episode: 1), name: "Pilot", runtimeMinutes: 23,
        url: nil),
      of: Candidate(
        title: "The Office", creator: "The Office", mediaType: .series, year: 2005,
        coverURL: URL(string: "https://static.tvmaze.com/uploads/images/a.jpg"), sourceURL: page,
        externalID: "tvmaze:526"))

    #expect(series.coverCredit == CoverCredit(source: .tvmaze, url: page))
  }

  /// A Commons file (CC BY or BY-SA) is credited by a link to its page, which names the author
  /// and the licence.
  @Test func commonsCoversLinkToTheirFilePage() throws {
    let journal = try makeJournal()
    let poster = URL(
      string:
        "https://commons.wikimedia.org/wiki/Special:FilePath/Heat%20(1995)%20poster.jpg?width=600")
    let film = try log(.film, cover: poster, source: nil, in: journal)

    #expect(
      film.coverCredit
        == CoverCredit(
          source: .wikimediaCommons,
          url: URL(string: "https://commons.wikimedia.org/wiki/File:Heat%20(1995)%20poster.jpg")))
  }

  @Test func commonsThumbnailsLinkToTheirFilePage() {
    let thumb = URL(
      string:
        "https://upload.wikimedia.org/wikipedia/commons/thumb/a/ab/Ursula_Le_Guin.jpg/600px-Ursula_Le_Guin.jpg"
    )
    let original = URL(
      string: "https://upload.wikimedia.org/wikipedia/commons/a/ab/Ursula_Le_Guin.jpg")
    let page = CoverCredit(
      source: .wikimediaCommons,
      url: URL(string: "https://commons.wikimedia.org/wiki/File:Ursula_Le_Guin.jpg"))

    #expect(CoverCredit.forPicture(thumb) == page)
    #expect(CoverCredit.forPicture(original) == page)
  }

  /// Open Library asks for a link back: the book's page there, else Open Library's.
  @Test func openLibraryCoversLinkBack() throws {
    let journal = try makeJournal()
    let work = URL(string: "https://openlibrary.org/works/OL1W")!
    let book = try log(
      .book, cover: URL(string: "https://covers.openlibrary.org/b/id/1-L.jpg"), source: work,
      in: journal)

    #expect(book.coverCredit == CoverCredit(source: .openLibrary, url: work))
    #expect(
      CoverCredit.forPicture(URL(string: "https://covers.openlibrary.org/b/olid/OL7M-L.jpg"))
        == CoverCredit(source: .openLibrary, url: URL(string: "https://openlibrary.org/books/OL7M"))
    )
    #expect(
      CoverCredit.forPicture(URL(string: "https://covers.openlibrary.org/b/id/1-L.jpg"))
        == CoverCredit(source: .openLibrary, url: URL(string: "https://openlibrary.org")))
  }

  /// Slots, collections and voices show pictures too: TVmaze's link back to TVmaze.
  @Test func aTVmazePictureLinksBack() {
    let art = URL(string: "https://static.tvmaze.com/uploads/images/a.jpg")
    let show = URL(string: "https://www.tvmaze.com/shows/526/the-office")!

    #expect(
      CoverCredit.forPicture(art, page: show) == CoverCredit(source: .tvmaze, url: show))
    #expect(
      CoverCredit.forPicture(art)
        == CoverCredit(source: .tvmaze, url: URL(string: "https://www.tvmaze.com")))
  }

  @Test func otherCoversHaveNoCredit() throws {
    let journal = try makeJournal()
    let typed = try journal.logItem(title: "No cover", mediaType: .book)
    let article = try log(
      .article, cover: URL(string: "https://example.com/preview.jpg"),
      source: URL(string: "https://example.com/post"), in: journal)

    #expect(typed.coverCredit == nil)
    #expect(article.coverCredit == nil)
    #expect(CoverCredit.forPicture(nil) == nil)
    #expect(CoverCredit.forPicture(URL(string: "mull-cover:own.jpg")) == nil)
  }

  /// The credit follows the cover shown: a Commons poster chosen in place of Apple's.
  @Test func aChosenCoverBringsItsOwnCredit() throws {
    let journal = try makeJournal()
    let film = try log(
      .film, cover: appleArt, source: URL(string: "https://itunes.apple.com/us/movie/x/id3"),
      in: journal)
    let poster = URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath/X.jpg")

    try journal.setCover(poster, ofEntry: film.id)

    #expect(
      try journal.items().first?.coverCredit
        == CoverCredit(
          source: .wikimediaCommons,
          url: URL(string: "https://commons.wikimedia.org/wiki/File:X.jpg")))
  }

  @Test func anAppleBooksCoverFoundLaterLinksToAppleBooks() async throws {
    let journal = try makeJournal()
    let book = try journal.logItem(title: "The Final Empire", mediaType: .book)
    let store = URL(string: "https://books.apple.com/us/book/the-final-empire/id4")!
    let apple = FixedSource(
      result: .success([
        Candidate(
          title: "The Final Empire", creator: "Brandon Sanderson", mediaType: .book, year: nil,
          coverURL: appleArt, sourceURL: store, externalID: "itunes:4")
      ]))

    await journal.enrichBooks(
      using: FixedSource(result: .success([])), coverFallback: apple, pause: .zero)

    let enriched = try #require(try journal.items().first { $0.id == book.id })
    #expect(enriched.coverCredit == CoverCredit(source: .appleBooks, url: store))
  }

  @Test func anAppleCoverWithoutAStorePageGetsOneOnTheNextPass() async throws {
    let journal = try makeJournal()
    // As earlier passes left it: an Apple Books cover, but only the Open Library page.
    let book = try log(
      .book, cover: appleArt, source: URL(string: "https://openlibrary.org/works/OL1W"),
      in: journal)
    #expect(book.coverCredit == CoverCredit(source: .appleBooks, url: nil))
    let store = URL(string: "https://books.apple.com/us/book/something/id5")!
    let apple = FixedSource(
      result: .success([
        Candidate(
          title: "Something", creator: "Someone", mediaType: .book, year: nil,
          coverURL: appleArt, sourceURL: store, externalID: "itunes:5")
      ]))

    await journal.enrichBooks(
      using: FixedSource(result: .success([])), coverFallback: apple, pause: .zero)

    #expect(
      try journal.items().first?.coverCredit == CoverCredit(source: .appleBooks, url: store))
  }

  @Test func aBackupKeepsTheStorePage() async throws {
    let journal = try makeJournal()
    _ = try journal.logItem(title: "The Final Empire", mediaType: .book)
    let store = URL(string: "https://books.apple.com/us/book/the-final-empire/id4")!
    await journal.enrichBooks(
      using: FixedSource(result: .success([])),
      coverFallback: FixedSource(
        result: .success([
          Candidate(
            title: "The Final Empire", creator: nil, mediaType: .book, year: nil,
            coverURL: appleArt, sourceURL: store, externalID: nil)
        ])), pause: .zero)

    let restored = try makeJournal()
    try restored.restore(from: try journal.backupData())

    #expect(try restored.items().first?.coverCredit?.url == store)
  }
}

/// YouTube asks apps to make clear it is the source of its thumbnails.
@MainActor
@Suite struct YouTubeCreditTests {
  @Test func aYouTubeThumbnailLinksToItsVideo() throws {
    let journal = try makeJournal()
    let video = URL(string: "https://www.youtube.com/watch?v=abc")!
    let entry = try journal.logItem(
      Candidate(
        title: "A talk", creator: "A channel", mediaType: .video, year: nil,
        coverURL: URL(string: "https://i.ytimg.com/vi/abc/hqdefault.jpg"), sourceURL: video,
        externalID: "youtube:abc"))

    #expect(entry.coverCredit == CoverCredit(source: .youtube, url: video))
  }

  @Test func aThumbnailWithoutItsVideoLinksToYouTube() {
    #expect(
      CoverCredit.forPicture(URL(string: "https://i.ytimg.com/vi/abc/mqdefault.jpg"))
        == CoverCredit(source: .youtube, url: URL(string: "https://www.youtube.com")))
  }
}

/// Apple artwork on a collection (its cover, a slot's) is shown next to a link to the store item
/// too: the slot's own Apple page, else the show's.
@MainActor
@Suite struct CollectionCoverCreditTests {
  private let art = URL(string: "https://is1-ssl.mzstatic.com/image/thumb/a/600x600bb.jpg")!
  private let showPage = URL(string: "https://podcasts.apple.com/podcast/id42")!

  private func podcast(slotURL: URL?, in journal: Journal) throws -> CollectionOverview {
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:42",
        slots: [
          CollectionSlot(
            id: "guid-1", title: "Tesla", mediaType: .podcastEpisode, url: slotURL, coverURL: art)
        ],
        coverURL: art))
    return try #require(try journal.collection(id))
  }

  @Test func aPodcastWallsAppleCoverLinksToTheShow() throws {
    let wall = try podcast(slotURL: nil, in: try makeJournal())

    #expect(wall.coverCredit == CoverCredit(source: .applePodcasts, url: showPage))
    #expect(wall.slots[0].coverCredit == CoverCredit(source: .applePodcasts, url: showPage))
  }

  @Test func aSlotWithItsOwnApplePageLinksThere() throws {
    let episode = URL(string: "https://podcasts.apple.com/us/podcast/tesla/id42?i=7")!
    let wall = try podcast(slotURL: episode, in: try makeJournal())

    #expect(wall.slots[0].coverCredit == CoverCredit(source: .applePodcasts, url: episode))
  }

  @Test func aSlotLinkedOutsideAppleFallsBackToTheShow() throws {
    let wall = try podcast(
      slotURL: URL(string: "https://acquired.fm/episodes/tesla"), in: try makeJournal())

    #expect(wall.slots[0].coverCredit == CoverCredit(source: .applePodcasts, url: showPage))
  }

  @Test func anAppleBookInAListLinksToAppleBooks() throws {
    let journal = try makeJournal()
    let page = URL(string: "https://books.apple.com/us/book/dune/id9")!
    let list = try journal.newCollection(named: "Summer")
    _ = try journal.addSlot(
      Candidate(
        title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: art,
        sourceURL: page, externalID: "applebooks:9"),
      to: list)
    let wall = try #require(try journal.collection(list))

    #expect(wall.slots[0].coverCredit == CoverCredit(source: .appleBooks, url: page))
  }

  @Test func freeCoversKeepTheirCredit() throws {
    let journal = try makeJournal()
    let cover = URL(string: "https://covers.openlibrary.org/b/olid/OL7M-L.jpg")!
    let id = try journal.addCollection(
      FoundCollection(
        kind: .author, title: "Frank Herbert", sourceID: "wikidata:Q1",
        slots: [CollectionSlot(id: "wikidata:Q2", title: "Dune", mediaType: .book, coverURL: cover)]
      ))
    let wall = try #require(try journal.collection(id))

    #expect(
      wall.slots[0].coverCredit
        == CoverCredit(source: .openLibrary, url: URL(string: "https://openlibrary.org/books/OL7M"))
    )
    #expect(wall.coverCredit == nil)
  }
}
