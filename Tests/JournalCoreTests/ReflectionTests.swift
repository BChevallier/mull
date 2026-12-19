import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct ReflectionTests {
  // MARK: Default fields

  @Test func finishedItemStartsWithRatingTwoTakeawaysAConnectionAndAReview() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens")

    let reflection = try journal.savedReflection(for: item.id)

    #expect(reflection.rating == nil)
    #expect(
      reflection.fields.map(\.kind) == [.takeaway, .takeaway, .connection, .review])
    #expect(reflection.fields.allSatisfy { $0.answer.isEmpty })
  }

  @Test func saveStoresTheReflection() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens")
    var edited = try answering(journal.savedReflection(for: item.id), first: "Myths scale trust")
    edited.rating = 4

    try journal.saveReflection(edited, for: item.id)

    #expect(try journal.savedReflection(for: item.id) == edited)
  }

  @Test func aSavedReflectionSurvivesARelaunch() throws {
    try withTemporaryStore { store in
      let itemID: UUID
      var edited: Reflection
      do {
        let journal = try Journal(location: .file(store))
        itemID = try journal.logItem(title: "Sapiens").id
        edited = try answering(journal.savedReflection(for: itemID), first: "Kept")
        edited.rating = 5
        try journal.saveReflection(edited, for: itemID)
      }
      let relaunched = try Journal(location: .file(store))

      #expect(try relaunched.savedReflection(for: itemID) == edited)
    }
  }

  @Test func aSavedReflectionCanBeEditedAgain() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens")
    let first = try answering(journal.savedReflection(for: item.id), first: "First thought")
    try journal.saveReflection(first, for: item.id)

    let second = answering(first, first: "Better thought")
    try journal.saveReflection(second, for: item.id)
    #expect(try journal.savedReflection(for: item.id) == second)
  }

  @Test func savingKeepsTheFieldOrder() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens")
    var edited = try journal.savedReflection(for: item.id)
    for index in edited.fields.indices { edited.fields[index].answer = "Answer \(index)" }

    try journal.saveReflection(edited, for: item.id)

    #expect(
      try journal.savedReflection(for: item.id).fields.map(\.answer)
        == ["Answer 0", "Answer 1", "Answer 2", "Answer 3"])
  }

  // MARK: Just reflected

  @Test func theFirstWrittenAnswerIsReported() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens")
    let written = try answering(journal.savedReflection(for: item.id), first: "Myths")

    #expect(try journal.saveReflection(written, for: item.id))
  }

  @Test func aRatingAloneIsNotReported() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens")
    var rated = try journal.savedReflection(for: item.id)
    rated.rating = 4
    rated.fields[0].answer = "   "

    #expect(try !journal.saveReflection(rated, for: item.id))
  }

  @Test func editingOrAddingAnswersLaterIsNotReported() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens")
    let first = try answering(journal.savedReflection(for: item.id), first: "Myths")
    try journal.saveReflection(first, for: item.id)

    var more = answering(first, first: "Myths scale trust")
    more.fields[2].answer = "Like Harari's other book"

    #expect(try !journal.saveReflection(more, for: item.id))
  }

  // MARK: Validation

  @Test(arguments: [0, 6, -1])
  func ratingOutsideOneToFiveIsRejected(rating: Int) throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens")
    var edited = try journal.savedReflection(for: item.id)
    edited.rating = rating

    #expect(throws: JournalError.invalidRating) { try journal.saveReflection(edited, for: item.id) }
  }

  @Test func anUnknownItemIsReported() throws {
    let journal = try makeJournal()

    #expect(throws: JournalError.itemNotFound) { try journal.savedReflection(for: UUID()) }
  }
}

// MARK: Helpers

func answering(_ reflection: Reflection, first answer: String) -> Reflection {
  var copy = reflection
  copy.fields[0].answer = answer
  return copy
}

func withTemporaryStore(_ body: (URL) throws -> Void) throws {
  let dir = FileManager.default.temporaryDirectory
    .appendingPathComponent(UUID().uuidString, isDirectory: true)
  defer { try? FileManager.default.removeItem(at: dir) }
  try body(dir.appendingPathComponent("Journal.store"))
}

/// An open reflection pane and a change made elsewhere (the Safari extension, another window):
/// the pane takes the journal's copy only when it has nothing unsaved, so it never writes a
/// stale copy back.
@Suite struct ReloadedReflectionTests {
  private func reflection(_ answer: String) -> Reflection {
    Reflection(
      rating: nil,
      fields: [
        ReflectionField(
          id: UUID(uuidString: "7C8D1C51-4B0E-4C8A-9C1B-1C1B1C1B1C1B")!, kind: .takeaway,
          answer: answer)
      ],
      tags: [])
  }

  @Test func aChangeElsewhereIsShown() {
    let old = reflection("old")
    let new = reflection("written in Safari")
    #expect(Reflection.reloaded(shown: old, lastSaved: old, stored: new) == new)
  }

  @Test func nothingChangedKeepsWhatsShown() {
    let old = reflection("old")
    #expect(Reflection.reloaded(shown: old, lastSaved: old, stored: old) == nil)
  }

  @Test func unsavedTypingIsKept() {
    let typed = reflection("typing")
    #expect(
      Reflection.reloaded(
        shown: typed, lastSaved: reflection("old"), stored: reflection("written in Safari"))
        == nil)
  }

  @Test func beforeThePaneLoadedNothingIsReplaced() {
    #expect(
      Reflection.reloaded(shown: reflection(""), lastSaved: nil, stored: reflection("x")) == nil)
  }
}
