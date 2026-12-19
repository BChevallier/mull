import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct EditInPlaceTests {
  @Test func titleCreatorAndTypeCanBeChanged() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Tesla")

    try journal.updateDetails(
      of: item.id, title: "  Tesla  ", creator: "Acquired", mediaType: .podcastEpisode)

    let updated = try #require(try journal.items().first)
    #expect(updated.title == "Tesla")
    #expect(updated.creator == "Acquired")
    #expect(updated.mediaType == .podcastEpisode)
    #expect(try journal.savedReflection(for: item.id).fields.count == 4)  // fields untouched
  }

  @Test func aBlankTitleIsRefusedAndABlankCreatorClearsIt() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Tesla")

    #expect(throws: JournalError.emptyTitle) {
      try journal.updateDetails(of: item.id, title: " ", creator: nil, mediaType: nil)
    }
    try journal.updateDetails(of: item.id, title: "Tesla", creator: "  ", mediaType: nil)
    #expect(try journal.items().first?.creator == nil)
  }

  @Test func renamingABuiltInPromptKeepsTheFieldsAndAnswers() {
    var reflection = Reflection(fields: [
      ReflectionField(kind: .takeaway, answer: "a"), ReflectionField(kind: .takeaway),
      ReflectionField(kind: .connection),
    ])

    reflection.renamePrompt(of: .takeaway, to: "What surprised me")
    reflection.renamePrompt(of: .connection, to: "  ")

    #expect(reflection.fields.map(\.kind) == [.takeaway, .takeaway, .connection])
    #expect(reflection.fields.map(\.prompt) == ["What surprised me", "What surprised me", nil])
    #expect(reflection.fields[0].answer == "a")
  }

  @Test func renamedPromptsShowUpInTheExport() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Tesla")
    var reflection = try journal.savedReflection(for: item.id)
    reflection.renamePrompt(of: .takeaway, to: "What surprised me")
    reflection.renamePrompt(of: .connection, to: "Where have I seen this before?")
    reflection.fields[0].answer = "The Roadster was a funding device."
    reflection.fields[2].answer = "Like Nvidia's gaming GPUs funding CUDA."
    try journal.saveReflection(reflection, for: item.id)

    let note = try #require(try journal.exportVault().first { $0.path.hasPrefix("Items/") })
      .contents

    #expect(note.contains("## What surprised me\n- The Roadster was a funding device."))
    #expect(note.contains("## Where have I seen this before?\nLike Nvidia"))
  }
}
