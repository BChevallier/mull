import Foundation
import Testing

@testable import JournalCore

/// The pane saves on every change: many saves in a row behave like one.
@MainActor
@Suite struct ContinuousSaveTests {
  @Test func savingOnEveryKeystrokeKeepsOneCopyOfTheLatestText() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Essay", mediaType: .article)
    var reflection = try journal.savedReflection(for: item.id)
    let fieldCount = reflection.fields.count

    for text in ["R", "Re", "Rei", "Reinvest"] {
      reflection.fields[0].answer = text
      try journal.saveReflection(reflection, for: item.id)
    }

    let saved = try journal.savedReflection(for: item.id)
    #expect(saved.fields.count == fieldCount)
    #expect(saved.fields[0].answer == "Reinvest")
    #expect(saved.fields[0].id == reflection.fields[0].id)
  }

}
