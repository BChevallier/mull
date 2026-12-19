import Foundation
import Testing

@testable import JournalCore

/// The chips' rules: which media can be chosen, how Tab moves, when All returns.
@Suite struct MediumFilterChoiceTests {
  @Test func theChoicesAreAllThenEachMediumSearchCanFind() {
    #expect(MediumFilter.choices == [nil, .book, .film, .series, .podcastEpisode])
  }

  @Test func tabMovesToTheNextChoiceAndWrapsAround() {
    let choices = MediumFilter.choices
    #expect(MediumFilter.next(after: nil, in: choices, step: 1) == .book)
    #expect(MediumFilter.next(after: .podcastEpisode, in: choices, step: 1) == nil)
    #expect(MediumFilter.next(after: nil, in: choices, step: -1) == .podcastEpisode)
  }

  @Test func refiningTheSameSearchKeepsTheMedium() {
    #expect(MediumFilter.keeps(from: "dune", to: "dune part two"))
    #expect(MediumFilter.keeps(from: "dune part two", to: "dune part"))
  }

  @Test func aNewSearchStartsAtAll() {
    #expect(!MediumFilter.keeps(from: "dune", to: "sapiens"))
    #expect(!MediumFilter.keeps(from: "dune", to: ""))
  }
}
