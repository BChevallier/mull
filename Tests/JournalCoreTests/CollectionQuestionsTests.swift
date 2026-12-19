import Foundation
import Testing

@testable import JournalCore

/// A collection's own questions (Acquired: "What would I steal?"): asked when one of its slots
/// is logged, not otherwise. Hand-made lists can have them; "Want to" can't.
@MainActor
@Suite struct CollectionQuestionsTests {
  private func acquired(_ journal: Journal) throws -> UUID {
    try journal.addCollection(
      FoundCollection(
        kind: .podcast, title: "Acquired", sourceID: "itunes-show:1",
        slots: [CollectionSlot(id: "guid:1", title: "Tesla", mediaType: .podcastEpisode)]))
  }

  private func prompts(_ journal: Journal, of entry: UUID) throws -> [String] {
    try journal.savedReflection(for: entry).fields.compactMap(\.prompt)
  }

  @Test func loggingASlotAsksTheCollectionsQuestions() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    try journal.setQuestions([" What would I steal? ", "", "Who else does this?"], of: id)
    #expect(
      try journal.collection(id)?.questions == ["What would I steal?", "Who else does this?"])

    let entry = try journal.logSlot(try #require(try journal.collection(id)?.slots.first).id)

    let asked = try prompts(journal, of: entry.id)
    #expect(asked.suffix(2) == ["What would I steal?", "Who else does this?"])
  }

  /// One question stays one, even typed over two lines.
  @Test func aQuestionOverTwoLinesStaysOne() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)

    try journal.setQuestions(["What would I steal?\nAnd why?"], of: id)

    #expect(try journal.collection(id)?.questions == ["What would I steal? And why?"])
  }

  @Test func otherLogsDontAskThem() throws {
    let journal = try makeJournal()
    let id = try acquired(journal)
    try journal.setQuestions(["What would I steal?"], of: id)

    let entry = try journal.logItem(title: "Tesla", mediaType: .podcastEpisode)

    #expect(try !prompts(journal, of: entry.id).contains("What would I steal?"))
  }

  @Test func aHandMadeListCanHaveQuestionsWantToCant() throws {
    let journal = try makeJournal()
    let list = try journal.newCollection(named: "Desert island")
    let wantTo = try journal.ensureWantTo()

    try journal.setQuestions(["Would I take it again?"], of: list)

    #expect(try journal.collection(list)?.questions == ["Would I take it again?"])
    #expect(try journal.collection(list)?.canHaveQuestions == true)
    #expect(try journal.collection(wantTo)?.canHaveQuestions == false)
    #expect(throws: JournalError.cannotChangeWantTo) {
      try journal.setQuestions(["Why?"], of: wantTo)
    }
  }
}

/// `journal-2026-12-14-before-questions.store` was written as of e8876b0, before collections
/// had their own questions: Acquired (Tesla) and the list "Desert island" (Dune), nothing logged.
@MainActor
@Suite struct QuestionsUpgradeTests {
  @Test func olderCollectionsHaveNoQuestionsAndCanTakeSome() throws {
    let journal = try openStoreFixture("journal-2026-12-14-before-questions")
    let acquired = try #require(try journal.collections().first { $0.title == "Acquired" })
    #expect(acquired.questions.isEmpty)

    try journal.setQuestions(["What would I steal?"], of: acquired.id)
    let entry = try journal.logSlot(try #require(acquired.slots.first).id)

    #expect(try journal.savedReflection(for: entry.id).fields.last?.prompt == "What would I steal?")
  }
}
