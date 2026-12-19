import Foundation
import Testing

@testable import JournalCore

/// The default templates: takeaways, the connection question, then a review where it fits.
@MainActor
@Suite struct DefaultTemplateTests {
  private let full: [FieldKind] = [.takeaway, .takeaway, .connection, .review]
  private let short: [FieldKind] = [.takeaway, .takeaway, .connection]

  private func kinds(_ journal: Journal, _ item: LoggedItem) throws -> [FieldKind] {
    try journal.savedReflection(for: item.id).fields.map(\.kind)
  }

  @Test func eachTypeStartsWithItsLayout() throws {
    let journal = try makeJournal()
    let expected: [(MediaType?, [FieldKind])] = [
      (.book, full), (.film, full), (.podcastEpisode, full), (nil, full),
      (.video, short), (.article, short),
    ]
    for (type, layout) in expected {
      let item = try journal.logItem(title: "Item", mediaType: type)
      #expect(try kinds(journal, item) == layout, "\(String(describing: type))")
    }
  }

  @Test func episodesHaveTheirOwn() throws {
    let journal = try makeJournal()
    let show = Candidate(
      title: "Severance", creator: "Severance", mediaType: .series, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "tvmaze:1")
    let episode = try journal.logEpisode(
      TVEpisode(
        id: 1, place: EpisodePlace(season: 1, episode: 1), name: "Pilot", runtimeMinutes: 50,
        url: nil),
      of: show)

    #expect(try kinds(journal, episode) == [.takeaway, .takeaway, .connection, .review])
  }

  @Test func defaultHeadersComeFromTheFieldsNotFromPrompts() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Dune", mediaType: .film)

    #expect(try journal.savedReflection(for: item.id).fields.allSatisfy { $0.prompt == nil })
  }

  @Test func aSavedTemplateStaysAndResetBringsTheNewDefault() throws {
    let journal = try makeJournal()
    try journal.makeDefault(
      Reflection(fields: [ReflectionField(kind: .takeaway, prompt: "Mine")]), for: .book)

    #expect(try journal.template(for: .book).fields.map(\.prompt) == ["Mine"])
    try journal.resetTemplate(for: .book)
    #expect(try journal.template(for: .book).fields.map(\.kind) == full)
  }

  @Test func aReviewIsExportedUnderItsHeading() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Dune", mediaType: .book)
    var reflection = try journal.savedReflection(for: item.id)
    reflection.fields[3].answer = "A slow start, then unforgettable."
    try journal.saveReflection(reflection, for: item.id)

    let note = try #require(try journal.exportVault().first { $0.path == "Items/Dune (book).md" })
    #expect(note.contents.contains("## Review\nA slow start, then unforgettable."))
  }
}
