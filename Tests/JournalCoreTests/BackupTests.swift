import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct BackupTests {
  /// A journal using every kind of data a backup has to carry.
  private func richJournal() throws -> Journal {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let book = try journal.logItem(
      Candidate(
        title: "Schachnovelle", creator: "Stefan Zweig", mediaType: .book, year: 1943,
        coverURL: URL(string: "https://covers.openlibrary.org/b/id/1-L.jpg"),
        sourceURL: URL(string: "https://openlibrary.org/works/OL1W"),
        externalID: "openlibrary:/works/OL1W", durationMinutes: 132))
    var reflection = try journal.savedReflection(for: book.id)
    reflection.rating = 4
    reflection.tags = ["chess"]
    reflection.fields[0].answer = "Isolation sharpens, then breaks."
    try journal.saveReflection(reflection, for: book.id)

    clock.advance(by: 3_600)  // distinct times, so the order is well defined
    let podcast = try journal.logItem(title: "Tesla", mediaType: .podcastEpisode)
    try journal.setStatus(podcast.id, .inProgress)
    let session = try journal.logSession(on: podcast.id, label: "first hour")
    var sessionReflection = session.reflection
    sessionReflection.fields[0].answer = "Roadster as funding."
    try journal.saveSession(session.id, label: "first hour", reflection: sessionReflection)
    try journal.saveForLater(podcast.id)
    try journal.makeDefault(
      Reflection(fields: [ReflectionField(kind: .custom, prompt: "Best quote?")]), for: .video)
    return journal
  }

  @Test func aRoundTripGivesBackTheSameJournal() throws {
    let original = try richJournal()
    let copy = try makeJournal()

    let summary = try copy.restore(from: try original.backupData())

    #expect(summary.added == 2)
    #expect(try copy.items() == original.items())
    for item in try original.items() {
      #expect(try copy.savedReflection(for: item.id) == original.savedReflection(for: item.id))
      #expect(try copy.sessions(of: item.id) == original.sessions(of: item.id))
    }
    #expect(try copy.savedForLater().map(\.id) == original.savedForLater().map(\.id))
    #expect(
      try copy.isDefaultLayout(
        Reflection(fields: [ReflectionField(kind: .custom, prompt: "Best quote?")]), for: .video))
  }

  @Test func restoringTwiceDoesNotDuplicate() throws {
    let original = try richJournal()
    let copy = try makeJournal()
    let data = try original.backupData()

    try copy.restore(from: data)
    let second = try copy.restore(from: data)

    #expect(second.added == 0)
    #expect(second.updated == 2)
    #expect(try copy.items().count == 2)
  }

  /// mull 2 starts fresh: a backup from mull 1 (format version 1) is refused, not merged.
  @Test func aBackupFromMull1IsRefused() throws {
    let journal = try makeJournal()
    let mull1 = Data(#"{"version":1,"items":[],"templates":{}}"#.utf8)

    #expect(throws: JournalError.backupFromMull1) { try journal.restore(from: mull1) }
  }

  @Test func aBackupFromANewerVersionIsRefused() throws {
    let data = Data(#"{"version": 999, "items": [], "templates": {}}"#.utf8)
    #expect(throws: JournalError.unsupportedBackupVersion(999)) {
      try makeJournal().restore(from: data)
    }
  }
}
