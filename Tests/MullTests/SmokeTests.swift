import JournalCore
import Testing

@testable import Mull

@MainActor
@Test func contentViewBuildsWithAJournal() throws {
  _ = ContentView(journal: try Journal(location: .inMemory))
}
