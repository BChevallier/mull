import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct SessionTests {
  @Test func itemsAreFinishedUnlessMarkedInProgress() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)
    #expect(!item.isInProgress)

    try journal.setStatus(item.id, .inProgress)

    #expect(try journal.items().first?.isInProgress == true)
  }

  @Test func sessionsStartWithOneTakeawayAndStayInOrder() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)
    try journal.setStatus(item.id, .inProgress)

    let first = try journal.logSession(on: item.id, label: "ch. 1–2")
    clock.advance(by: 86_400)
    _ = try journal.logSession(on: item.id, label: "ch. 3–4")

    #expect(first.reflection.fields.map(\.kind) == [.takeaway])
    #expect(try journal.sessions(of: item.id).map(\.label) == ["ch. 1–2", "ch. 3–4"])
  }

  /// Logged with its takeaway in one step: there's no moment where the session exists
  /// without it.
  @Test func aSessionIsLoggedWithItsTakeaway() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)

    let session = try journal.logSession(
      on: item.id, label: "ch. 1", takeaway: "Gossip built the first large groups.")

    #expect(session.reflection.fields.first?.answer == "Gossip built the first large groups.")
    #expect(
      try journal.sessions(of: item.id).first?.reflection.fields.first?.answer
        == "Gossip built the first large groups.")
  }

  @Test func aSessionKeepsWhatWasWritten() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)
    let session = try journal.logSession(on: item.id, label: "ch. 1")
    var reflection = session.reflection
    reflection.fields[0].answer = "Gossip built the first large groups."

    try journal.saveSession(session.id, label: "ch. 1–3", reflection: reflection)

    let saved = try #require(try journal.sessions(of: item.id).first)
    #expect(saved.label == "ch. 1–3")
    #expect(saved.reflection.fields[0].answer == "Gossip built the first large groups.")
  }

  @Test func finishingMovesTheItemToTodayAndKeepsSessions() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)
    try journal.setStatus(item.id, .inProgress)
    _ = try journal.logSession(on: item.id, label: "ch. 1")
    clock.advance(by: 10 * 86_400)

    try journal.setStatus(item.id, .finished)

    let finished = try #require(try journal.items().first)
    #expect(!finished.isInProgress)
    #expect(finished.loggedAt == clock.now)
    #expect(try journal.sessions(of: item.id).count == 1)
  }
}

@MainActor
@Suite struct RemoveSessionTests {
  @Test func removingASessionKeepsTheOthersInOrder() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)
    for label in ["ch. 1", "ch. 2", "ch. 3"] {
      _ = try journal.logSession(on: item.id, label: label)
      clock.advance(by: 60)
    }
    let middle = try #require(try journal.sessions(of: item.id).first { $0.label == "ch. 2" })

    try journal.removeSession(middle.id)

    #expect(try journal.sessions(of: item.id).map(\.label) == ["ch. 1", "ch. 3"])
  }
}
