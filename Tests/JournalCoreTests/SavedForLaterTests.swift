import Foundation
import Testing

@testable import JournalCore

private let day: TimeInterval = 86_400

@MainActor
@Suite struct SavedForLaterTests {
  @Test func aSavedItemIsListedAtFullStrength() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let item = try journal.logItem(title: "Tesla")

    try journal.saveForLater(item.id)

    let saved = try journal.savedForLater()
    #expect(saved.map(\.item.id) == [item.id])
    #expect(saved.first?.opacity == 1)
  }

  @Test func itFadesOverSevenDaysThenLeavesTheList() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let item = try journal.logItem(title: "Tesla")
    try journal.saveForLater(item.id)

    clock.advance(by: 3.5 * day)
    let halfway = try #require(try journal.savedForLater().first?.opacity)
    #expect(halfway < 1 && halfway > Journal.savedForLaterMinimumOpacity)

    clock.advance(by: 3.6 * day)
    #expect(try journal.savedForLater().isEmpty)
    #expect(try journal.items().map(\.id) == [item.id])  // still in the library
  }

  @Test func savingAReflectionClearsIt() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Tesla")
    try journal.saveForLater(item.id)

    var reflection = try journal.savedReflection(for: item.id)
    reflection.fields[0].answer = "Finally wrote it down"
    try journal.saveReflection(reflection, for: item.id)

    #expect(try journal.savedForLater().isEmpty)
  }

  @Test func newestSavedFirst() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let older = try journal.logItem(title: "Older")
    let newer = try journal.logItem(title: "Newer")
    try journal.saveForLater(older.id)
    clock.advance(by: 60)
    try journal.saveForLater(newer.id)

    #expect(try journal.savedForLater().map(\.item.title) == ["Newer", "Older"])
  }

  @Test func anItemCanBeTakenBackOutOfSavedForLater() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Tesla")
    try journal.saveForLater(item.id)
    #expect(try journal.isSavedForLater(item.id))

    try journal.unsaveForLater(item.id)

    #expect(try journal.savedForLater().isEmpty)
    #expect(try !journal.isSavedForLater(item.id))
    #expect(try journal.items().map(\.id) == [item.id])  // still in the library
  }

  @Test func anItemThatHasFadedOutIsNoLongerSaved() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let item = try journal.logItem(title: "Tesla")
    try journal.saveForLater(item.id)

    clock.advance(by: 8 * day)

    #expect(try !journal.isSavedForLater(item.id))
  }
}
