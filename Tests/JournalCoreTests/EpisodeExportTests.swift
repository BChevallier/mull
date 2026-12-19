import Foundation
import Testing

@testable import JournalCore

/// Episodes in Obsidian, Markdown and backups.
@MainActor
@Suite struct EpisodeExportTests {
  private let show = Candidate(
    title: "Breaking Bad", creator: "Breaking Bad", mediaType: .series, year: 2008, coverURL: nil,
    sourceURL: nil, externalID: "tvmaze:169")

  private func journal() throws -> Journal {
    let journal = try makeJournal()
    _ = try journal.logEpisode(
      TVEpisode(
        id: 1, place: EpisodePlace(season: 2, episode: 6), name: "Mandala", runtimeMinutes: 47,
        url: nil),
      of: show)
    return journal
  }

  @Test func anEpisodeNoteSortsByPlaceAndCarriesShowSeasonAndEpisode() throws {
    let files = try journal().exportVault()

    let note = try #require(files.first { $0.path == "Items/Breaking Bad S02E06 Mandala.md" })
    #expect(note.contents.contains("show: \"Breaking Bad\""))
    #expect(note.contents.contains("season: 2"))
    #expect(note.contents.contains("episode: 6"))
    #expect(note.contents.contains("type: series"))
  }

  @Test func markdownCarriesThePlace() throws {
    let journal = try journal()

    let markdown = try journal.exportMarkdown()
    #expect(markdown.contains { $0.path == "Breaking Bad S02E06 Mandala.md" })
    #expect(markdown.contains { $0.contents.contains("S2 · E6") })
  }

  @Test func aBackupRestoresEpisodes() throws {
    let journal = try journal()

    let restored = try makeJournal()
    try restored.restore(from: try journal.backupData())

    let items = try restored.items()
    #expect(items.first { $0.title == "Mandala" }?.place == "S2 · E6")
  }
}
