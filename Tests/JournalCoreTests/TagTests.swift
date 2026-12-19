import Foundation
import Testing

@testable import JournalCore

@MainActor
private func tag(_ title: String, with tags: [String], in journal: Journal) throws -> LoggedItem {
  let item = try journal.logItem(title: title)
  var reflection = try journal.savedReflection(for: item.id)
  reflection.tags = tags
  try journal.saveReflection(reflection, for: item.id)
  return item
}

@MainActor
@Suite struct TagTests {
  @Test func tagsAreSavedWithTheReflection() throws {
    let journal = try makeJournal()
    let item = try tag("Tesla", with: ["strategy", "founders"], in: journal)

    #expect(try journal.savedReflection(for: item.id).tags == ["strategy", "founders"])
    #expect(try journal.items().first?.tags == ["strategy", "founders"])
  }

  @Test func existingSpellingIsReusedAndDuplicatesDropped() throws {
    let journal = try makeJournal()
    _ = try tag("Tesla", with: ["Strategy"], in: journal)

    let item = try tag("Nvidia", with: [" strategy ", "STRATEGY", "  chips  "], in: journal)

    #expect(try journal.savedReflection(for: item.id).tags == ["Strategy", "chips"])
  }

  @Test func suggestionsMatchThePrefixMostUsedFirst() throws {
    let journal = try makeJournal()
    _ = try tag("A", with: ["history", "health"], in: journal)
    _ = try tag("B", with: ["health"], in: journal)
    _ = try tag("C", with: ["strategy"], in: journal)

    #expect(try journal.tagSuggestions(for: "H") == ["health", "history"])
    #expect(try journal.tagSuggestions(for: "") == ["health", "history", "strategy"])
  }

  /// Tags the entry already has aren't suggested again, whatever their case; five at most.
  @Test func suggestionsLeaveOutTheEntrysTagsAndStopAtFive() throws {
    let journal = try makeJournal()
    _ = try tag("A", with: ["a1", "a2", "a3", "a4", "a5", "a6", "history"], in: journal)

    let suggested = try journal.tagSuggestions(for: "", besides: ["History"])

    #expect(suggested == ["a1", "a2", "a3", "a4", "a5"])
  }

}
