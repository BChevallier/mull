import Foundation
import Testing

@testable import JournalCore

/// Stored IDs keep their exact prefixes: journals and backups hold them.
@Suite struct SourceIDTests {
  @Test func storedPrefixesNeverChange() {
    #expect(
      SourceID.allCases.map(\.rawValue) == [
        "openlibrary", "applebooks", "wikidata", "tvmaze", "tvmaze-episode", "itunes",
        "itunes-show", "podcast-episode", "youtube", "guid", "link",
      ])
    #expect(SourceID.wikidata.id("Q42") == "wikidata:Q42")
    #expect(SourceID.openLibrary.id("/works/OL1W") == "openlibrary:/works/OL1W")
  }

  @Test func theValueIsWhatFollowsItsOwnPrefixOnly() {
    #expect(SourceID.tvmaze.value(in: "tvmaze:169") == "169")
    #expect(SourceID.link.value(in: "link:https://a.com/x:y") == "https://a.com/x:y")
    #expect(SourceID.tvmaze.value(in: "tvmaze-episode:12") == nil)
    #expect(SourceID.tvmaze.value(in: "169") == nil)
  }

  @Test func aStoredIDSaysItsSource() {
    #expect(SourceID(of: "tvmaze-episode:12") == .tvmazeEpisode)
    #expect(SourceID(of: "link:https://example.com/a:b") == .link)
    #expect(SourceID(of: "Q42") == nil)
    #expect(SourceID(of: nil) == nil)
  }
}
