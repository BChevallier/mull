import Foundation
import Testing

@testable import JournalCore

/// A voice's page: everything from them, minimal, newest first.
@MainActor
@Suite struct VoiceTests {
  @Test func aVoiceListsEveryEntryFromThemNewestFirst() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    func log(_ title: String, _ type: MediaType) throws {
      _ = try journal.logItem(
        Candidate(
          title: title, creator: "Kubrick", mediaType: type, year: nil, coverURL: nil,
          sourceURL: nil, externalID: nil))
      clock.advance(by: 60)
    }
    try log("2001: A Space Odyssey", .film)
    try log("The Shining", .film)
    try log("A book about Kubrick", .book)
    _ = try journal.logItem(title: "Someone else's")

    let entries = try journal.voiceEntries("Kubrick")

    #expect(
      entries.map(\.title) == ["A book about Kubrick", "The Shining", "2001: A Space Odyssey"])
    #expect(entries.first?.mediaType == .book)
  }

  @Test func anEntryCarriesItsRating() throws {
    let journal = try makeJournal()
    let film = try journal.logItem(
      Candidate(
        title: "Arrival", creator: "Denis Villeneuve", mediaType: .film, year: nil,
        coverURL: nil, sourceURL: nil, externalID: nil))
    var reflection = try journal.savedReflection(for: film.id)
    reflection.rating = 4
    try journal.saveReflection(reflection, for: film.id)

    #expect(try journal.voiceEntries("Denis Villeneuve").first?.rating == 4)
  }

  @Test func whatYouKeptCarriesTheRating() throws {
    let journal = try makeJournal()
    let film = try journal.logItem(
      Candidate(
        title: "Arrival", creator: "Denis Villeneuve", mediaType: .film, year: nil,
        coverURL: nil, sourceURL: nil, externalID: nil))
    var reflection = try journal.savedReflection(for: film.id)
    reflection.rating = 5
    reflection.fields[0].answer = "Language shapes time."
    try journal.saveReflection(reflection, for: film.id)

    #expect(try journal.kept(from: "Denis Villeneuve").first?.rating == 5)
  }

  @Test func entriesWithoutTakeawaysAreListedToo() throws {
    let journal = try makeJournal()
    _ = try journal.logItem(
      Candidate(
        title: "Barry Lyndon", creator: "Kubrick", mediaType: .film, year: nil, coverURL: nil,
        sourceURL: nil, externalID: nil))

    #expect(try journal.kept(from: "Kubrick").isEmpty)
    #expect(try journal.voiceEntries("Kubrick").count == 1)
  }
}
