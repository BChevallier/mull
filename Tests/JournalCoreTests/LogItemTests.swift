import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct LogItemTests {
  @Test func anEntryIsFoundByItsID() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)

    #expect(try journal.item(item.id)?.title == "Sapiens")
    #expect(try journal.item(UUID()) == nil)
  }

  @Test func loggedItemAppearsInTheJournal() throws {
    let journal = try makeJournal()

    try journal.logItem(title: "Sapiens")

    #expect(try journal.items().map(\.title) == ["Sapiens"])
  }

  @Test func newestItemComesFirst() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)

    try journal.logItem(title: "Older")
    clock.advance(by: 60)
    try journal.logItem(title: "Newer")

    #expect(try journal.items().map(\.title) == ["Newer", "Older"])
  }

  @Test func loggedDateComesFromTheClock() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)

    let item = try journal.logItem(title: "Sapiens")

    #expect(item.loggedAt == clock.now)
  }

  @Test func titleIsTrimmed() throws {
    let journal = try makeJournal()

    let item = try journal.logItem(title: "  Sapiens \n")

    #expect(item.title == "Sapiens")
  }

  @Test(arguments: ["", "   ", "\n\t"])
  func blankTitleIsRejected(title: String) throws {
    let journal = try makeJournal()

    #expect(throws: JournalError.emptyTitle) { try journal.logItem(title: title) }
    #expect(try journal.items().isEmpty)
  }

  @Test func typedItemHasNoMediaTypeYet() throws {
    let journal = try makeJournal()

    let item = try journal.logItem(title: "Sapiens")

    #expect(item.mediaType == nil)
  }

  @Test func itemsSurviveARelaunch() throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = dir.appendingPathComponent("Journal.store")

    do {
      let journal = try Journal(location: .file(store))
      try journal.logItem(title: "Sapiens")
    }
    let relaunched = try Journal(location: .file(store))

    #expect(try relaunched.items().map(\.title) == ["Sapiens"])
  }
}
