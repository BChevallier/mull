import JournalCore

/// What a value typed by hand becomes.
enum TypedInput {
  /// A length typed in the pane: `.some(nil)` clears it, `nil` means it couldn't be read (left
  /// as is).
  static func minutes(_ text: String) -> Int?? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return .some(nil) }
    return ReadingTime.minutes(typed: trimmed).map { .some($0) }
  }

  /// A template field's prompt: `nil` (the kind's default shows) when it's empty or the default.
  static func prompt(_ text: String, default defaultPrompt: String) -> String? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    return trimmed.isEmpty || trimmed == defaultPrompt ? nil : trimmed
  }
}
