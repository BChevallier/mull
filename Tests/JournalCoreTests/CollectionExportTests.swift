import Foundation
import Testing

@testable import JournalCore

/// The Markdown and Obsidian exports add one note per collection: its titles in order, the
/// logged ones linked to their entry notes, removed ones left out, and its review.
@MainActor
@Suite struct CollectionExportTests {
  /// A hand-made list: Dune logged and reviewed, Solaris grey, Heat removed.
  private func journalWithList() throws -> (Journal, UUID) {
    let journal = try makeJournal()
    let id = try journal.newCollection(named: "Desert island")
    for (title, mediaType) in [("Dune", MediaType.book), ("Solaris", .book), ("Heat", .film)] {
      try journal.addSlot(
        Candidate(
          title: title, creator: nil, mediaType: mediaType, year: nil, coverURL: nil,
          sourceURL: nil, externalID: "test:\(title)"),
        to: id)
    }
    let slots = try #require(try journal.collection(id)).slots
    try journal.logSlot(slots[0].id)
    try journal.removeSlot(slots[2].id)
    return (journal, id)
  }

  @Test func theVaultHasANotePerCollection() throws {
    let (journal, id) = try journalWithList()
    try journal.logSlot(try #require(try journal.collection(id)?.slots[1]).id)
    try journal.saveReview(
      CollectionReview(rating: 4, takeaways: ["Sand and ice."], text: "Two deserts."), of: id)

    let note = try #require(
      try journal.exportVault().first { $0.path == "Collections/Desert island.md" })

    #expect(
      note.contents == """
        ---
        mull_id: collection-\(id.uuidString)
        ---

        # Desert island

        - [[Dune (book)]]
        - [[Solaris (book)]]

        ## Review
        ★★★★

        - Sand and ice.

        Two deserts.

        """)
  }

  @Test func greySlotsAreListedWithoutALink() throws {
    let (journal, _) = try journalWithList()

    let note = try #require(
      try journal.exportVault().first { $0.path == "Collections/Desert island.md" })

    #expect(note.contents.contains("- [[Dune (book)]]\n- Solaris\n"))
    #expect(!note.contents.contains("Heat"))
    #expect(!note.contents.contains("## Review"))
  }

  /// Renamed, its note moves instead of being written twice.
  @Test func aReexportUpdatesTheNoteWithoutDuplicates() throws {
    let (journal, id) = try journalWithList()
    let first = try journal.exportVault()
    let existing = Dictionary(uniqueKeysWithValues: first.map { ($0.path, $0.contents) })
    try journal.renameCollection(id, to: "Lighthouse")

    let plan = VaultPlan.make(export: try journal.exportVault(), existing: existing)

    #expect(
      plan.contains(.move(from: "Collections/Desert island.md", to: "Collections/Lighthouse.md")))
    #expect(
      !plan.contains {
        if case .write("Collections/Desert island.md", _) = $0 { true } else { false }
      })
  }

  @Test func theMarkdownExportHasANotePerCollection() throws {
    let (journal, _) = try journalWithList()

    let note = try #require(
      try journal.exportMarkdown().first { $0.path == "Desert island (collection).md" })

    #expect(
      note.contents == """
        # Desert island

        - [Dune](Dune%20(book).md)
        - Solaris

        """)
  }
}
