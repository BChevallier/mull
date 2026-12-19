import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct TemplateTests {
  @Test func makeDefaultShapesFutureItemsOfThatTypeOnly() throws {
    let journal = try makeJournal()
    let earlier = try journal.logItem(title: "Earlier book", mediaType: .book)
    var layout = try journal.savedReflection(for: earlier.id)
    layout.fields.removeLast(2)  // the connection and the review gone
    layout.fields.append(ReflectionField(kind: .custom, prompt: "Would I reread it?"))
    layout.fields[0].answer = "An answer that must not become part of the template"

    try journal.makeDefault(layout, for: .book)

    let next = try journal.logItem(title: "Next book", mediaType: .book)
    let fields = try journal.savedReflection(for: next.id).fields
    #expect(fields.map(\.kind) == [.takeaway, .takeaway, .custom])
    #expect(fields.last?.prompt == "Would I reread it?")
    #expect(fields.allSatisfy { $0.answer.isEmpty })
    // Earlier items and other types keep their fields.
    #expect(try journal.savedReflection(for: earlier.id).fields.count == 4)
    let podcast = try journal.logItem(title: "A podcast", mediaType: .podcastEpisode)
    #expect(try journal.savedReflection(for: podcast.id).fields.count == 4)
  }

  @Test func paneEditsStayOnTheItem() throws {
    let journal = try makeJournal()
    let first = try journal.logItem(title: "First", mediaType: .video)
    var edited = try journal.savedReflection(for: first.id)
    edited.fields.remove(at: 0)
    edited.fields.append(ReflectionField(kind: .custom, prompt: "What would I do differently?"))

    try journal.saveReflection(edited, for: first.id)

    #expect(
      try journal.savedReflection(for: first.id).fields.last?.prompt
        == "What would I do differently?")
    let second = try journal.logItem(title: "Second", mediaType: .video)
    #expect(try journal.savedReflection(for: second.id).fields.count == 3)
  }

  @Test func theDefaultButtonOnlyShowsWhenTheLayoutDiffers() throws {
    let journal = try makeJournal()
    let item = try journal.logItem(title: "Book", mediaType: .book)
    var reflection = try journal.savedReflection(for: item.id)
    reflection.fields[0].answer = "Answers don't count"

    #expect(try journal.isDefaultLayout(reflection, for: .book))

    reflection.fields.removeLast()
    #expect(try !journal.isDefaultLayout(reflection, for: .book))
  }

  @Test func aDefaultSurvivesARelaunch() throws {
    try withTemporaryStore { store in
      do {
        let journal = try Journal(location: .file(store))
        try journal.makeDefault(
          Reflection(fields: [ReflectionField(kind: .takeaway)]), for: .article)
      }
      let relaunched = try Journal(location: .file(store))
      let item = try relaunched.logItem(title: "Article", mediaType: .article)
      #expect(try relaunched.savedReflection(for: item.id).fields.map(\.kind) == [.takeaway])
    }
  }
}
