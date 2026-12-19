import Foundation
import Testing

@testable import JournalCore

/// A Series entry typed by hand (or a show TVmaze doesn't know) becomes an episode once its
/// show, season and episode are set.
@MainActor
@Suite struct TypedEpisodeTests {
  @Test func aTypedSeriesEntryAsksWhichEpisodeItIs() throws {
    let journal = try makeJournal()
    let typed = try journal.logItem(title: "The one with the cave", mediaType: .series)

    #expect(typed.needsEpisode)
  }

  @Test func settingTheEpisodeMakesItCountLikeAnyEpisode() throws {
    let journal = try makeJournal()
    let typed = try journal.logItem(title: "The one with the cave", mediaType: .series)

    try journal.setEpisode(of: typed.id, show: "Severance", season: 2, episode: 4)
    try journal.setDuration(of: typed.id, minutes: 50)

    let episode = try #require(try journal.items().first)
    #expect(!episode.needsEpisode)
    #expect(episode.creator == "Severance")
    #expect(episode.place == "S2 · E4")
    #expect(try journal.stats(period: .allTime).minutesByMedia[.series] == 50)
    #expect(try journal.people().first?.name == "Severance")
  }

  @Test func aBlankShowOrANonPositivePlaceIsRefused() throws {
    let journal = try makeJournal()
    let typed = try journal.logItem(title: "Something", mediaType: .series)

    #expect(throws: JournalError.self) {
      try journal.setEpisode(of: typed.id, show: "  ", season: 1, episode: 1)
    }
    #expect(throws: JournalError.self) {
      try journal.setEpisode(of: typed.id, show: "Severance", season: 1, episode: 0)
    }
    #expect(try journal.items().first?.needsEpisode == true)
  }

  @Test func episodesAndOtherMediaNeverAsk() throws {
    let journal = try makeJournal()
    let episode = try journal.logEpisode(
      TVEpisode(
        id: 1, place: EpisodePlace(season: 1, episode: 1), name: "Good News About Hell",
        runtimeMinutes: 57, url: nil),
      of: Candidate(
        title: "Severance", creator: "Severance", mediaType: .series, year: 2022, coverURL: nil,
        sourceURL: nil, externalID: "tvmaze:44933"))
    let book = try journal.logItem(title: "Sapiens", mediaType: .book)

    #expect(!episode.needsEpisode)
    #expect(!book.needsEpisode)
  }
}
