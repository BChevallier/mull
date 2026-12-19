import Foundation
import JournalCore
import Testing

@testable import Mull

@Suite struct RemovalRuleTests {
  @Test func emptyFieldsGoWithOneClick() {
    #expect(RemovalRule.removal(for: ReflectionField(kind: .takeaway)) == .click)
    #expect(RemovalRule.removal(for: ReflectionField(kind: .connection, answer: "   ")) == .click)
    #expect(RemovalRule.removal(for: ReflectionField(kind: .custom, prompt: " ")) == .click)
  }

  @Test func fieldsWithWritingNeedTheHold() {
    #expect(
      RemovalRule.removal(for: ReflectionField(kind: .takeaway, answer: "A thought")) == .hold)
    #expect(RemovalRule.removal(for: ReflectionField(kind: .connection, answer: "Like X")) == .hold)
  }

  @Test func anOwnQuestionIsContentEvenUnanswered() {
    #expect(
      RemovalRule.removal(for: ReflectionField(kind: .custom, prompt: "Best quote?")) == .hold)
    #expect(
      RemovalRule.removal(for: ReflectionField(kind: .custom, prompt: "Q", answer: "A")) == .hold)
    #expect(RemovalRule.removal(for: ReflectionField(kind: .custom, answer: "A")) == .hold)
  }

  @Test func tagsAreAlwaysOneClick() {
    #expect(RemovalRule.removalForTag == .click)
  }

  /// Taking a title out of a collection is held, never a stray click.
  @Test func aCollectionsTitleNeedsTheHold() {
    #expect(RemovalRule.removalForSlot == .hold)
  }

  @Test func templateFieldsWithTheirOwnPromptNeedTheHold() {
    #expect(RemovalRule.removal(forTemplateField: ReflectionField(kind: .takeaway)) == .click)
    #expect(
      RemovalRule.removal(forTemplateField: ReflectionField(kind: .custom, prompt: "Best quote?"))
        == .hold)
  }

  @Test func sessionsWithALabelOrAnAnswerNeedTheHold() {
    func session(_ label: String, _ answer: String) -> Session {
      Session(
        id: UUID(), label: label, date: Date(),
        reflection: Reflection(fields: [ReflectionField(kind: .takeaway, answer: answer)]))
    }
    #expect(RemovalRule.removal(for: session("", "")) == .click)
    #expect(RemovalRule.removal(for: session("ch. 3", "")) == .hold)
    #expect(RemovalRule.removal(for: session("", "A thought")) == .hold)
  }
}

@Suite struct LibrarySearchRuleTests {
  @Test func closedWhenEmptyAndNotFocused() {
    #expect(!LibrarySearchRule.staysOpen(text: "", isFocused: false))
  }

  @Test func openWhileFocusedOrHoldingText() {
    #expect(LibrarySearchRule.staysOpen(text: "", isFocused: true))
    #expect(LibrarySearchRule.staysOpen(text: "kahneman", isFocused: false))
  }
}
