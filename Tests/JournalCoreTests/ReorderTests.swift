import Foundation
import Testing

@testable import JournalCore

/// Hand-made collections ("Want to" included) are put in order by hand, like a playlist; that
/// order is their "Collection order". Those the engine fills keep the source's order.
@MainActor
@Suite struct ReorderTests {
  private func book(_ title: String) -> Candidate {
    Candidate(
      title: title, creator: "Someone", mediaType: .book, year: nil, coverURL: nil,
      sourceURL: nil, externalID: "openlibrary:/works/\(title)")
  }

  private func titles(_ journal: Journal, _ id: UUID) throws -> [String] {
    try #require(try journal.collection(id)).slots.map(\.title)
  }

  private func slot(_ journal: Journal, _ id: UUID, _ title: String) throws -> UUID {
    try #require(try journal.collection(id)?.slots.first { $0.title == title }).id
  }

  private func desertIsland(_ journal: Journal) throws -> UUID {
    let id = try journal.newCollection(named: "Desert island")
    for title in ["A", "B", "C", "D"] { try journal.addSlot(book(title), to: id) }
    return id
  }

  @Test func aTitleMovesBeforeAnother() throws {
    let journal = try makeJournal()
    let id = try desertIsland(journal)

    try journal.moveSlot(try slot(journal, id, "D"), before: try slot(journal, id, "B"))
    #expect(try titles(journal, id) == ["A", "D", "B", "C"])

    try journal.moveSlot(try slot(journal, id, "A"), before: try slot(journal, id, "C"))
    #expect(try titles(journal, id) == ["D", "B", "A", "C"])
  }

  /// Dropped on another title, it takes that one's place: after it when dragged down, before it
  /// when dragged up.
  @Test func aDroppedTitleTakesTheOtherOnesPlace() throws {
    let journal = try makeJournal()
    let id = try desertIsland(journal)

    try journal.moveSlot(try slot(journal, id, "A"), onto: try slot(journal, id, "C"))
    #expect(try titles(journal, id) == ["B", "C", "A", "D"])

    try journal.moveSlot(try slot(journal, id, "D"), onto: try slot(journal, id, "B"))
    #expect(try titles(journal, id) == ["D", "B", "C", "A"])

    try journal.moveSlot(try slot(journal, id, "B"), onto: try slot(journal, id, "A"))
    #expect(try titles(journal, id) == ["D", "C", "A", "B"])
  }

  @Test func aTitleMovesToTheEnd() throws {
    let journal = try makeJournal()
    let id = try desertIsland(journal)

    try journal.moveSlot(try slot(journal, id, "A"), before: nil)

    #expect(try titles(journal, id) == ["B", "C", "D", "A"])
  }

  /// A title taken out and brought back with Undo after a move comes back between the same two.
  @Test func aRemovedTitleKeepsItsPlaceThroughAMove() throws {
    let journal = try makeJournal()
    let id = try desertIsland(journal)
    let removal = try journal.removeSlot(try slot(journal, id, "B"))

    try journal.moveSlot(try slot(journal, id, "D"), before: try slot(journal, id, "A"))
    try journal.undo(removal)

    #expect(try titles(journal, id) == ["D", "A", "B", "C"])
  }

  @Test func wantToIsReordered() throws {
    let journal = try makeJournal()
    try journal.addToWantTo(book("A"))
    try journal.addToWantTo(book("B"))
    let id = try journal.ensureWantTo()

    try journal.moveSlot(try slot(journal, id, "B"), before: try slot(journal, id, "A"))

    #expect(try titles(journal, id) == ["B", "A"])
    #expect(try journal.collection(id)?.canReorder == true)
  }

  @Test func theEngineOrderIsKept() throws {
    let journal = try makeJournal()
    let id = try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:1",
        slots: [
          CollectionSlot(id: "a", title: "Tesla", mediaType: .podcastEpisode),
          CollectionSlot(id: "b", title: "Nvidia", mediaType: .podcastEpisode),
        ]))
    #expect(try journal.collection(id)?.canReorder == false)

    #expect(throws: JournalError.cannotReorder) {
      try journal.moveSlot(try slot(journal, id, "Nvidia"), before: try slot(journal, id, "Tesla"))
    }
    #expect(try titles(journal, id) == ["Tesla", "Nvidia"])
  }

  @Test func theOrderSurvivesARelaunch() throws {
    let url = FileManager.default.temporaryDirectory
      .appending(path: "reorder-\(UUID().uuidString)").appending(path: "Journal.store")
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let journal = try Journal(location: .file(url))
    let id = try desertIsland(journal)
    try journal.moveSlot(try slot(journal, id, "C"), before: try slot(journal, id, "A"))

    let reopened = try Journal(location: .file(url))

    #expect(try titles(reopened, id) == ["C", "A", "B", "D"])
  }
}
