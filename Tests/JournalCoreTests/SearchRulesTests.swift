import Foundation
import Testing

@testable import JournalCore

/// Search rules that span several sources.
@Suite struct SearchRulesTests {
  private func hit(
    _ title: String, _ type: MediaType, _ id: String, by creator: String? = nil,
    show: Bool = false, popularity: Double? = nil
  ) -> Candidate {
    Candidate(
      title: title, creator: creator, mediaType: type, year: nil, coverURL: nil,
      sourceURL: nil, externalID: id, isPodcastShow: show, popularity: popularity)
  }

  /// A famous book comes before podcasts of the same name (1 Dec 2026); the shows before the
  /// episodes, which give way.
  @Test func aFamousBookLeadsAndShowsLeadEpisodes() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("Sapiens", .podcastEpisode, "itunes:1"),
          hit("Sapiens", .podcastEpisode, "itunes-show:1", show: true),
          hit("Sapiens", .podcastEpisode, "itunes-show:2", show: true),
        ])),
      FixedSource(
        result: .success([
          hit("Sapiens", .book, "openlibrary:1", by: "Harari", popularity: 3000)
        ])),
    ])

    let ids = await lookup.search("sapiens").candidates.map(\.id)

    // Two podcasts at most in "All" (a show and an episode alike): the shows.
    #expect(ids == ["openlibrary:1", "itunes-show:1", "itunes-show:2"])
  }

  @Test func fameIsComparedAcrossSources() async {
    // Dostoevsky's novel (1,809 Apple ratings) is better known than an Open
    // Library study guide with 24 readers and editions.
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit(
            "Crime and Punishment", .book, "openlibrary:guide", by: "James Roberts",
            popularity: 24)
        ])),
      FixedSource(
        result: .success([
          hit(
            "Crime and Punishment", .book, "applebooks:1", by: "Fyodor Dostoyevsky",
            popularity: 1809)
        ])),
    ])

    let ids = await lookup.search("crime and punishment").candidates.map(\.id)

    #expect(ids == ["applebooks:1", "openlibrary:guide"])
  }

  @Test func twoOpenLibraryWorksWithTheSameTitleBothShow() async {
    let lookup = Lookup(sources: [
      FixedSource(
        result: .success([
          hit("Collected Stories", .book, "openlibrary:1", by: "Gabriel Marquez"),
          hit("Collected Stories", .book, "openlibrary:2", by: "Gabriel Marques"),
        ]))
    ])

    #expect(await lookup.search("collected stories").candidates.count == 2)
  }

  @Test func titleAndCreatorTypedWithASlipStillCountAsExact() {
    let novel = hit(
      "Crime and Punishment", .book, "applebooks:1", by: "Fyodor Dostoyevsky",
      popularity: 1809)
    #expect(Lookup.closeness(novel, "crime and punishement dostoyevsky") == 0)
  }

  @Test func aLinkResolvesWhateverTheMedium() async {
    let links = LinkResolver(transport: FakeTransport(Data()))
    let lookup = Lookup(sources: [], links: links)

    let result = await lookup.search("https://example.com/article", medium: .book)

    #expect(result.isLink)
  }
}
