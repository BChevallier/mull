import Foundation
import Observation
import Testing

@testable import JournalCore

/// Which views a save redraws. Typing in a reflection saves on every keystroke, so it must only
/// redraw what shows the text (the pane, search, a voice's page), not the Library or the walls,
/// which are worked out from the whole journal. Writing the first words of a takeaway (its gold
/// frame), a rating or a tag redraws everything.
@MainActor
@Suite struct RedrawTests {
  private let dune = Candidate(
    title: "Dune", creator: "Frank Herbert", mediaType: .book, year: 1965, coverURL: nil,
    sourceURL: nil, externalID: "openlibrary:/works/OL893415W")

  /// Whether reading `query` (as a view's body does) would be told about what `change` does.
  /// It's read once first, as by a view already on screen.
  private func redraws(_ query: () throws -> Void, after change: () throws -> Void) throws
    -> Bool
  {
    final class Flag: @unchecked Sendable { var told = false }
    let flag = Flag()
    try query()
    var failure: Error?
    withObservationTracking {
      do { try query() } catch { failure = error }
    } onChange: {
      flag.told = true
    }
    if let failure { throw failure }
    try change()
    return flag.told
  }

  /// Dune logged with "Sand" as its takeaway, in Want to; returns it and a way to type.
  private func dunePartlyWritten(_ journal: Journal) throws -> (UUID, (String) throws -> Void) {
    try journal.addToWantTo(dune)
    let item = try journal.logItem(dune).id
    let type: (String) throws -> Void = { text in
      var reflection = try journal.savedReflection(for: item)
      let index = try #require(reflection.fields.firstIndex { $0.kind == .takeaway })
      reflection.fields[index].answer = text
      try journal.saveReflection(reflection, for: item)
    }
    try type("Sand")
    return (item, type)
  }

  @Test func typingDoesNotRedrawTheLibraryOrTheWalls() throws {
    let journal = try makeJournal()
    let (_, type) = try dunePartlyWritten(journal)
    let wantTo = try journal.ensureWantTo()

    #expect(try !redraws({ _ = try journal.gallery(columns: 4) }, after: { try type("Sand d") }))
    #expect(try !redraws({ _ = try journal.items() }, after: { try type("Sand du") }))
    #expect(try !redraws({ _ = try journal.collection(wantTo) }, after: { try type("Sand dun") }))
    #expect(try !redraws({ _ = try journal.collections() }, after: { try type("Sand dune") }))
  }

  @Test func typingRedrawsWhatShowsTheText() throws {
    let journal = try makeJournal()
    let (item, type) = try dunePartlyWritten(journal)

    #expect(try redraws({ _ = try journal.savedReflection(for: item) }, after: { try type("S") }))
    #expect(try redraws({ _ = try journal.search("spice") }, after: { try type("Spice") }))
    #expect(try redraws({ _ = try journal.kept(from: "Frank Herbert") }, after: { try type("x") }))
    #expect(try journal.search("spice").map(\.title) == [])
    try type("The spice must flow")
    #expect(try journal.search("spice").map(\.title) == ["Dune"])
  }

  /// The first words of a takeaway give its slot a gold frame; emptying it takes it away.
  @Test func writingTheFirstWordsRedrawsTheWalls() throws {
    let journal = try makeJournal()
    let (_, type) = try dunePartlyWritten(journal)
    let wantTo = try journal.ensureWantTo()

    #expect(try redraws({ _ = try journal.collection(wantTo) }, after: { try type("") }))
    #expect(try journal.collection(wantTo)?.slots.first?.hasTakeaway == false)
    #expect(try redraws({ _ = try journal.collection(wantTo) }, after: { try type("Sand") }))
    #expect(try journal.collection(wantTo)?.slots.first?.hasTakeaway == true)
  }

  @Test func aRatingRedrawsTheLibrary() throws {
    let journal = try makeJournal()
    let (item, _) = try dunePartlyWritten(journal)

    let rate: () throws -> Void = {
      var reflection = try journal.savedReflection(for: item)
      reflection.rating = 5
      try journal.saveReflection(reflection, for: item)
    }
    #expect(try redraws({ _ = try journal.gallery(columns: 4) }, after: rate))
  }
}
