import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct LibrarySearchTests {
  private func journalWithItems() throws -> Journal {
    let journal = try makeJournal()
    let tesla = try journal.logItem(
      Candidate(
        title: "Tesla", creator: "Acquired", mediaType: .podcastEpisode, year: nil, coverURL: nil,
        sourceURL: nil, externalID: "t"))
    var reflection = try journal.savedReflection(for: tesla.id)
    reflection.fields[0].answer = "The Roadster was a funding device for pricing power."
    reflection.tags = ["Strategy"]
    try journal.saveReflection(reflection, for: tesla.id)
    try journal.logItem(title: "Der Proceß", mediaType: .book)
    return journal
  }

  @Test(arguments: ["tesla", "ACQUIRED", "strategy", "pricing power", "proceß", "process"])
  func findsByTitleCreatorTagOrWhatYouWrote(query: String) throws {
    let journal = try journalWithItems()
    #expect(try !journal.search(query).isEmpty, "\(query) should match")
  }

  /// "R&D" is one word: it doesn't match every entry with an "r", an "and" and a "d" in it.
  @Test func anAmpersandStaysPartOfItsWord() throws {
    let journal = try makeJournal()
    try journal.logItem(title: "The Grand Budapest Hotel", mediaType: .film)
    try journal.logItem(title: "How R&D Works", mediaType: .book)

    #expect(try journal.search("R&D").map(\.title) == ["How R&D Works"])
  }

  @Test func aChosenMediumNarrowsTheResults() throws {
    let journal = try journalWithItems()
    try journal.logItem(title: "Tesla", mediaType: .book)

    #expect(try journal.search("tesla", mediaType: .book).map(\.mediaType) == [.book])
    #expect(try journal.search("tesla", mediaType: nil).count == 2)
  }

  @Test func onlyMatchingItemsComeBack() throws {
    let journal = try journalWithItems()
    #expect(try journal.search("roadster").map(\.title) == ["Tesla"])
    #expect(try journal.search("nothing like this").isEmpty)
  }

  @Test func blankSearchFindsNothing() throws {
    #expect(try journalWithItems().search("  ").isEmpty)
  }
}
