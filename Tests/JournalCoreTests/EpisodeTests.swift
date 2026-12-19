import Foundation
import Testing

@testable import JournalCore

/// Episodes are entries, like podcast episodes. Breaking Bad (TVmaze 169, recorded 30 Nov
/// 2026): 62 episodes in five seasons of 7, 13, 13, 13 and 16; the show has ended.
@Suite struct TVmazeEpisodesTests {
  @Test func readsTheEpisodesAndWhetherTheShowHasEnded() async throws {
    let transport = FakeTransport(try fixture("tvmaze-breaking-bad-episodes"))

    let show = try await TVmazeSeriesSource(transport: transport).episodes(showID: "tvmaze:169")

    #expect(show.hasEnded)
    #expect(show.episodes.count == 62)
    let seventh = show.episodes[6]
    #expect(seventh.place == EpisodePlace(season: 1, episode: 7))
    #expect(seventh.name == "A No-Rough-Stuff-Type Deal")
    #expect(seventh.runtimeMinutes == 60)
    #expect(seventh.url?.host() == "www.tvmaze.com")
    #expect(
      transport.requested.first?.absoluteString == "https://api.tvmaze.com/shows/169?embed=episodes"
    )
  }
}

@Suite struct EpisodeListCacheTests {
  @Test func aShowsEpisodesAreAskedForOncePerSession() async throws {
    let transport = FakeTransport(try fixture("tvmaze-breaking-bad-episodes"))
    let source = TVmazeSeriesSource(transport: transport, cache: TVmazeEpisodeCache())

    _ = try await source.episodes(showID: "tvmaze:169")
    _ = try await source.episodes(showID: "tvmaze:169")

    #expect(transport.requested.count == 1)
  }
}

@MainActor
@Suite struct EpisodeTests {
  private let show = Candidate(
    title: "Breaking Bad", creator: "Breaking Bad", mediaType: .series, year: 2008,
    coverURL: URL(
      string: "https://static.tvmaze.com/uploads/images/medium_portrait/501/1253519.jpg"),
    sourceURL: URL(string: "https://www.tvmaze.com/shows/169/breaking-bad"),
    externalID: "tvmaze:169", durationMinutes: 60)

  private func episodes() async throws -> [TVEpisode] {
    try await TVmazeSeriesSource(
      transport: FakeTransport(try fixture("tvmaze-breaking-bad-episodes"))
    ).episodes(showID: "tvmaze:169").episodes
  }

  private func episode(_ season: Int, _ number: Int, in list: [TVEpisode]) throws -> TVEpisode {
    try #require(list.first { $0.place == EpisodePlace(season: season, episode: number) })
  }

  @Test func aNewShowStartsAtItsFirstEpisode() async throws {
    let journal = try makeJournal()
    let list = try await episodes()

    #expect(try journal.nextEpisode(ofShow: "Breaking Bad", in: list)?.name == "Pilot")
  }

  @Test func theNextEpisodeFollowsTheLastOneLoggedAcrossSeasons() async throws {
    let journal = try makeJournal()
    let list = try await episodes()
    _ = try journal.logEpisode(try episode(1, 7, in: list), of: show)

    let next = try journal.nextEpisode(ofShow: "Breaking Bad", in: list)

    #expect(next?.place == EpisodePlace(season: 2, episode: 1))
  }

  @Test func theNextEpisodeFollowsTheFurthestOneWhateverTheOrderLogged() async throws {
    let journal = try makeJournal()
    let list = try await episodes()
    _ = try journal.logEpisode(try episode(3, 4, in: list), of: show)
    _ = try journal.logEpisode(try episode(1, 2, in: list), of: show)  // a rewatch, logged later

    #expect(try journal.nextEpisode(ofShow: "Breaking Bad", in: list)?.place.label == "S3E5")
  }

  @Test func thereIsNoNextEpisodeAfterTheFinalOne() async throws {
    let journal = try makeJournal()
    let list = try await episodes()
    _ = try journal.logEpisode(try episode(5, 16, in: list), of: show)

    #expect(try journal.nextEpisode(ofShow: "Breaking Bad", in: list) == nil)
  }

  @Test func theSheetOpensOnTheNextEpisodesSeason() async throws {
    let journal = try makeJournal()
    let list = try await episodes()
    let show = TVShowEpisodes(hasEnded: true, episodes: list)
    func next() throws -> TVEpisode? { try journal.nextEpisode(ofShow: "Breaking Bad", in: list) }
    #expect(show.openingSeason(next: try next()) == 1)

    _ = try journal.logEpisode(try episode(2, 13, in: list), of: self.show)

    #expect(show.openingSeason(next: try next()) == 3)
  }

  @Test func theSheetOpensOnTheLastSeasonOnceEverythingIsLogged() async throws {
    let list = try await episodes()

    #expect(TVShowEpisodes(hasEnded: true, episodes: list).openingSeason(next: nil) == 5)
    #expect(TVShowEpisodes(hasEnded: false, episodes: []).openingSeason(next: nil) == nil)
  }

  @Test func anEpisodeIsAnEntryNamedAfterItselfByItsShow() async throws {
    let journal = try makeJournal()
    let list = try await episodes()

    let logged = try journal.logEpisode(try episode(1, 7, in: list), of: show)

    #expect(logged.title == "A No-Rough-Stuff-Type Deal")
    #expect(logged.creator == "Breaking Bad")
    #expect(logged.mediaType == .series)
    #expect(logged.episode == EpisodePlace(season: 1, episode: 7))
    #expect(logged.place == "S1 · E7")
    #expect(logged.durationMinutes == 60)
    #expect(logged.coverURL == show.coverURL)
    #expect(logged.coverCredit?.source == .tvmaze)
    #expect(logged.status == .finished)
  }

  @Test func anEpisodeAsksTwoTakeawaysTheConnectionAndAReview() async throws {
    let journal = try makeJournal()
    let logged = try journal.logEpisode(try episode(1, 1, in: try await episodes()), of: show)

    let fields = try journal.savedReflection(for: logged.id).fields
    #expect(fields.map(\.kind) == [.takeaway, .takeaway, .connection, .review])
  }

  @Test func theEpisodeAndWholeSeriesTemplatesAreSeparate() throws {
    let journal = try makeJournal()

    try journal.makeEpisodeDefault(
      Reflection(fields: [ReflectionField(kind: .takeaway, prompt: "One thing?")]))

    #expect(try journal.episodeTemplate().fields.map(\.prompt) == ["One thing?"])
    #expect(try journal.template(for: .series).fields.count == 4)
    try journal.resetEpisodeTemplate()
    #expect(try journal.episodeTemplate().fields.count == 4)
  }

  @Test func makeDefaultOnAnEpisodeChangesTheEpisodeTemplate() async throws {
    let journal = try makeJournal()
    let logged = try journal.logEpisode(try episode(1, 1, in: try await episodes()), of: show)
    var reflection = try journal.savedReflection(for: logged.id)
    reflection.fields.append(ReflectionField(kind: .custom, prompt: "Would I rewatch it?"))
    #expect(try !journal.isDefaultLayout(reflection, for: logged))

    try journal.makeDefault(reflection, for: logged)

    #expect(try journal.isDefaultLayout(reflection, for: logged))
    #expect(try journal.episodeTemplate().fields.count == 5)
    #expect(try journal.template(for: .series).fields.count == 4)
  }

  @Test func aBackupKeepsTheEpisodeTemplate() throws {
    let journal = try makeJournal()
    try journal.makeEpisodeDefault(
      Reflection(fields: [ReflectionField(kind: .takeaway, prompt: "One thing?")]))

    let restored = try makeJournal()
    try restored.restore(from: try journal.backupData())

    #expect(try restored.episodeTemplate().fields.first?.prompt == "One thing?")
  }

  @Test func anEpisodeInProgressTakesSessions() async throws {
    let journal = try makeJournal()
    let logged = try journal.logEpisode(try episode(5, 16, in: try await episodes()), of: show)

    try journal.setStatus(logged.id, .inProgress)
    _ = try journal.logSession(on: logged.id, label: "first half")

    #expect(try journal.sessions(of: logged.id).count == 1)
  }

  @Test func episodesCountHoursAndRankTheirShow() async throws {
    let journal = try makeJournal()
    let list = try await episodes()
    _ = try journal.logEpisode(try episode(1, 1, in: list), of: show)
    _ = try journal.logEpisode(try episode(1, 2, in: list), of: show)

    #expect(try journal.stats(period: .allTime).minutesByMedia[.series] == 120)
    let detail = try #require(try journal.stats(period: .allTime, mediaType: .series).breakdown)
    #expect(detail.topCreators.map(\.name) == ["Breaking Bad"])
  }
}
