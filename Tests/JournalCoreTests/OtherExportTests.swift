import Foundation
import Testing

@testable import JournalCore

@MainActor
@Suite struct OtherExportTests {
  private func journal() throws -> Journal {
    let journal = try makeJournal()
    let item = try journal.logItem(
      Candidate(
        title: "Tesla, \"the\" story", creator: "Acquired", mediaType: .podcastEpisode, year: nil,
        coverURL: nil, sourceURL: nil, externalID: "x", durationMinutes: 117))
    var reflection = try journal.savedReflection(for: item.id)
    reflection.rating = 5
    reflection.tags = ["strategy", "founders"]
    reflection.fields[0].answer = "Line one\nline two"
    try journal.saveReflection(reflection, for: item.id)
    return journal
  }

  /// Each medium is named the same in every export, in the words people already have in
  /// their notes: the vault's `type:` and note names, its template files, the Markdown line.
  @Test func everyMediumKeepsItsNameInEveryExport() throws {
    let journal = try makeJournal()
    for type in MediaType.allCases { _ = try journal.logItem(title: "A \(type)", mediaType: type) }
    _ = try journal.logItem(title: "A thing")

    let vault = try journal.exportVault()
    let markdown = try journal.exportMarkdown()

    let expected: [(MediaType?, key: String, name: String)] = [
      (.book, "book", "Book"), (.podcastEpisode, "podcast", "Podcast"), (.video, "video", "Video"),
      (.article, "article", "Article"), (.film, "film", "Film"), (.series, "series", "Series"),
      (nil, "unsorted", "Unsorted"),
    ]
    #expect(expected.count == MediaType.allCases.count + 1)
    for (type, key, name) in expected {
      let title = type.map { "A \($0)" } ?? "A thing"
      let note = try #require(vault.first { $0.path == "Items/\(title) (\(key)).md" })
      #expect(note.contents.contains("type: \(key)\n"))
      let plain = try #require(markdown.first { $0.path == "\(title) (\(key)).md" })
      #expect(plain.contents.contains("*\(name) · "))
      if type != nil {
        let template = try #require(vault.first { $0.path == "Templates/\(name).md" })
        #expect(template.contents.contains("type: \(key)\ncreator: "))
        #expect(template.contents.contains("mull_id: template-\(key)\n"))
      }
    }
  }

  @Test func markdownHasNoObsidianOnlySyntax() throws {
    let files = try journal().exportMarkdown()

    let note = try #require(files.first).contents
    #expect(files.count == 1)
    #expect(note.hasPrefix("# Tesla, \"the\" story"))
    #expect(note.contains("Podcast · Acquired"))
    #expect(note.contains("★★★★★"))
    #expect(note.contains("## Takeaways"))
    #expect(!note.contains("[[") && !note.contains("---"))
  }

}
