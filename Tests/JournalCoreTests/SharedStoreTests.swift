import Foundation
import Testing

@testable import JournalCore

/// The app and the Safari extension open the same store file. What one writes, the other must
/// see after `refresh()` (the app calls it when it comes to the front).
@MainActor
@Suite struct SharedStoreTests {
  private let file = FileManager.default.temporaryDirectory
    .appending(path: "shared-\(UUID().uuidString)").appending(path: "Journal.store")

  private func open() throws -> Journal {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    return try Journal(location: .file(file))
  }

  @Test func anEntryLoggedElsewhereShowsUp() throws {
    let app = try open()
    #expect(try app.items().isEmpty)

    try open().logItem(title: "From Safari")
    app.refresh()

    #expect(try app.items().map(\.title) == ["From Safari"])
  }

  @Test func aReflectionWrittenElsewhereShowsUp() throws {
    let app = try open()
    let item = try app.logItem(title: "Essay")
    _ = try app.savedReflection(for: item.id)  // the app has it loaded

    let safari = try open()
    var reflection = try safari.savedReflection(for: item.id)
    reflection.fields[0].answer = "Written in Safari"
    reflection.rating = 4
    try safari.saveReflection(reflection, for: item.id)
    app.refresh()

    #expect(try app.savedReflection(for: item.id).fields[0].answer == "Written in Safari")
    #expect(try app.items().first?.rating == 4)
  }
}
