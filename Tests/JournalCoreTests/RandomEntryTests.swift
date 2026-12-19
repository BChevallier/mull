import Foundation
import Testing

@testable import JournalCore

/// The dice: a random entry to reread, preferring ones with something written.
@MainActor
@Suite struct RandomEntryTests {
  /// Deterministic, so a test can try many rolls.
  struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return state
    }
  }

  private func write(_ text: String, in item: LoggedItem, _ journal: Journal) throws {
    var reflection = try journal.savedReflection(for: item.id)
    reflection.fields[0].answer = text
    try journal.saveReflection(reflection, for: item.id)
  }

  @Test func picksOnlyEntriesWithSomethingWritten() throws {
    let journal = try Journal(location: .inMemory)
    let written = try journal.logItem(title: "Schachnovelle")
    try write("Isolation sharpens and breaks.", in: written, journal)
    try journal.logItem(title: "Empty one")
    try journal.logItem(title: "Another empty one")
    var random = Seeded(state: 1)

    for _ in 0..<20 {
      #expect(try journal.randomEntry(excluding: nil, using: &random)?.id == written.id)
    }
  }

  @Test func fallsBackToAnyEntryWhenNothingIsWritten() throws {
    let journal = try Journal(location: .inMemory)
    let only = try journal.logItem(title: "Nothing written")
    var random = Seeded(state: 2)

    #expect(try journal.randomEntry(excluding: nil, using: &random)?.id == only.id)
  }

  @Test func neverTheEntryThatIsOpen() throws {
    let journal = try Journal(location: .inMemory)
    let open = try journal.logItem(title: "Open")
    let other = try journal.logItem(title: "Other")
    try write("a", in: open, journal)
    try write("b", in: other, journal)
    var random = Seeded(state: 3)

    for _ in 0..<20 {
      #expect(try journal.randomEntry(excluding: open.id, using: &random)?.id == other.id)
    }
  }

  @Test func eachEntryWithWritingCanComeUp() throws {
    let journal = try Journal(location: .inMemory)
    var ids: Set<UUID> = []
    for title in ["A", "B", "C"] {
      let item = try journal.logItem(title: title)
      try write("x", in: item, journal)
      ids.insert(item.id)
    }
    var random = Seeded(state: 4)

    var seen: Set<UUID> = []
    for _ in 0..<60 {
      if let id = try journal.randomEntry(excluding: nil, using: &random)?.id { seen.insert(id) }
    }
    #expect(seen == ids)
  }

  @Test func nothingWhenTheJournalIsEmptyOrOnlyHasTheOpenOne() throws {
    let journal = try Journal(location: .inMemory)
    var random = Seeded(state: 5)
    #expect(try journal.randomEntry(excluding: nil, using: &random) == nil)
    let only = try journal.logItem(title: "Only")
    #expect(try journal.randomEntry(excluding: only.id, using: &random) == nil)
  }
}
