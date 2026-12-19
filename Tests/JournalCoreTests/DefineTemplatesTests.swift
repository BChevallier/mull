import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct DefineTemplatesTests {
  @Test func theBuiltInLayoutShowsUntilATypeHasItsOwn() throws {
    let journal = try makeJournal()

    #expect(
      try journal.template(for: .book).fields.map(\.kind) == [
        .takeaway, .takeaway, .connection, .review,
      ])
    #expect(try !journal.hasOwnTemplate(for: .book))

    try journal.makeDefault(Reflection(fields: [ReflectionField(kind: .takeaway)]), for: .book)

    #expect(try journal.template(for: .book).fields.map(\.kind) == [.takeaway])
    #expect(try journal.hasOwnTemplate(for: .book))
  }

  @Test func resetGoesBackToTheBuiltInLayout() throws {
    let journal = try makeJournal()
    try journal.makeDefault(Reflection(fields: [ReflectionField(kind: .takeaway)]), for: .video)

    try journal.resetTemplate(for: .video)

    #expect(try !journal.hasOwnTemplate(for: .video))
    let item = try journal.logItem(title: "A video", mediaType: .video)
    #expect(try journal.savedReflection(for: item.id).fields.count == 3)
  }

  @Test func aSessionAlwaysStartsWithOnePlainField() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Sapiens", mediaType: .book)

    let session = try journal.logSession(on: item.id, label: "ch. 1")

    #expect(session.reflection.fields.map(\.kind) == [.takeaway])
    #expect(session.reflection.fields.first?.prompt == nil)
  }

}
