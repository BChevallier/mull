import Foundation
import Testing

@testable import JournalCore

/// Finished, in progress or stopped: every media type can be given up on.
@MainActor
@Suite struct StatusTests {
  @Test func newItemsAreFinished() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)
    #expect(item.status == .finished)
  }

  @Test func stoppingAnItemInProgressMovesItToToday() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let item = try journal.logItem(title: "Infinite Jest", mediaType: .book)
    try journal.setStatus(item.id, .inProgress)
    clock.advance(by: 10 * 86_400)

    try journal.setStatus(item.id, .stopped)

    let stopped = try #require(try journal.items().first)
    #expect(stopped.status == .stopped)
    #expect(!stopped.isInProgress)
    #expect(stopped.loggedAt == clock.now)
  }

  @Test func aStoppedItemCanBePickedUpAgainAndFinished() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Infinite Jest", mediaType: .book)
    try journal.setStatus(item.id, .stopped)

    try journal.setStatus(item.id, .inProgress)
    #expect(try journal.items().first?.status == .inProgress)
    try journal.setStatus(item.id, .finished)
    #expect(try journal.items().first?.status == .finished)
  }

  @Test func theInProgressSwitchStillWorks() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)
    try journal.setStatus(item.id, .stopped)

    try journal.setStatus(item.id, .inProgress)
    #expect(try journal.items().first?.status == .inProgress)
    try journal.setStatus(item.id, .finished)
    #expect(try journal.items().first?.status == .finished)
  }

  @Test func exportsSayStopped() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Infinite Jest", mediaType: .book)
    try journal.setStatus(item.id, .stopped)

    let note = try #require(
      try journal.exportVault().first { $0.path.hasPrefix("Items/Infinite Jest") })
    #expect(note.contents.contains("status: stopped"))
    let markdown = try #require(try journal.exportMarkdown().first)
    #expect(markdown.contents.contains("Stopped"))
  }

  @Test func aBackupKeepsTheStatus() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Infinite Jest", mediaType: .book)
    try journal.setStatus(item.id, .stopped)
    let data = try journal.backupData()

    let restored = try makeJournal()
    try restored.restore(from: data)

    #expect(try restored.items().first?.status == .stopped)
  }
}
