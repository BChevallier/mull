import Foundation
import SwiftData
import Testing

@testable import JournalCore

@MainActor
@Suite struct DeleteItemTests {
  @Test func deletingAnEntryRemovesItWithItsReflectionAndSessions() throws {
    let journal = try makeJournal()
    let kept = try journal.logItem(title: "Kept", mediaType: .book)
    let gone = try journal.logItem(title: "Gone", mediaType: .book)
    var reflection = try journal.savedReflection(for: gone.id)
    reflection.fields[0].answer = "Saved"
    try journal.saveReflection(reflection, for: gone.id)
    _ = try journal.logSession(on: gone.id, label: "Part 1")

    try journal.deleteItem(gone.id)

    #expect(try journal.items().map(\.title) == [kept.title])
    #expect(try journal.sessions(of: gone.id).isEmpty)
    #expect(throws: JournalError.itemNotFound) { try journal.savedReflection(for: gone.id) }
    #expect(try journal.search("Gone").isEmpty)
  }

  @Test func deletingAnUnknownEntryDoesNothing() throws {
    let journal = try makeJournal()
    _ = try journal.logItem(title: "Kept")

    try journal.deleteItem(UUID())

    #expect(try journal.items().count == 1)
  }
}
