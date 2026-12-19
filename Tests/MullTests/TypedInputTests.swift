import Testing

@testable import Mull

/// What a hand-typed value becomes: a length in the pane, a question's prompt in Templates.
@Suite struct TypedInputTests {
  @Test func anEmptyLengthClearsIt() {
    #expect(TypedInput.minutes("") == .some(nil))
    #expect(TypedInput.minutes("   ") == .some(nil))
  }

  @Test func aReadableLengthIsKept() {
    #expect(TypedInput.minutes("1h 30") == .some(90))
    #expect(TypedInput.minutes(" 90 min ") == .some(90))
    #expect(TypedInput.minutes("1:30") == .some(90))
  }

  /// `nil`: the text can't be read, so the length stays as it was.
  @Test func anUnreadableLengthChangesNothing() {
    #expect(TypedInput.minutes("soon") == nil)
    #expect(TypedInput.minutes("0") == nil)
  }

  @Test func anOwnPromptIsKeptTrimmed() {
    #expect(TypedInput.prompt("  Best quote? ", default: "Takeaway") == "Best quote?")
  }

  /// No own prompt: the field shows its kind's default again.
  @Test func anEmptyOrDefaultPromptIsDropped() {
    #expect(TypedInput.prompt("", default: "Takeaway") == nil)
    #expect(TypedInput.prompt("   ", default: "Takeaway") == nil)
    #expect(TypedInput.prompt("Takeaway", default: "Takeaway") == nil)
    #expect(TypedInput.prompt(" Takeaway ", default: "Takeaway") == nil)
  }
}
