import Foundation

extension CollectionRecord {
  var questions: [String] {
    questionsRaw.split(separator: "\n").map(String.init)
  }
}

extension Journal {
  /// Sets a collection's own questions (blank ones left out), asked when one of its slots is
  /// logged. "Want to" has none.
  public func setQuestions(_ questions: [String], of id: UUID) throws {
    guard let record = try collectionRecord(id: id) else { throw JournalError.itemNotFound }
    guard record.sourceID != Self.wantToSourceID else { throw JournalError.cannotChangeWantTo }
    record.questionsRaw =
      questions
      // One per line in storage: a line break typed inside one becomes a space.
      .map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .joined(separator: "\n")
    try commit()
  }

  /// Adds the questions to an entry just logged from a slot, after its own fields.
  func ask(_ questions: [String], on entryID: UUID) throws {
    guard !questions.isEmpty else { return }
    let record = try itemRecord(entryID)
    let count = record.fields?.count ?? 0
    for (index, prompt) in questions.enumerated() {
      let field = FieldRecord(ReflectionField(kind: .custom, prompt: prompt), order: count + index)
      field.item = record
      context.insert(field)
    }
    try commit()
  }
}
