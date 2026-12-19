import Foundation
import Testing

@testable import JournalCore

/// The Collections tab's overview: collections by when they were last opened, how far along each
/// is (by hours where every slot has a length, else by items), and Unfinished or Finished only.
@MainActor
@Suite struct OverviewTests {
  private func found(
    _ title: String, kind: CollectionKind = .podcast, minutes: [Int?] = [nil, nil]
  ) -> FoundCollection {
    FoundCollection(
      kind: kind, title: title, sourceID: "test:\(title)",
      slots: minutes.enumerated().map { index, length in
        CollectionSlot(
          id: "\(title):\(index)", title: "\(title) \(index + 1)",
          mediaType: .podcastEpisode, durationMinutes: length)
      })
  }

  private func log(_ title: String, of show: String, in journal: Journal) throws {
    try journal.logItem(
      Candidate(
        title: title, creator: show, mediaType: .podcastEpisode, year: nil, coverURL: nil,
        sourceURL: nil, externalID: nil))
  }

  @Test func theLastOpenedComesFirstAndANewOneCountsAsJustOpened() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    let acquired = try journal.addCollection(found("Acquired"))
    clock.advance(by: 60)
    try journal.addCollection(found("Founders"))
    #expect(try journal.collections().map(\.title) == ["Founders", "Acquired"])

    clock.advance(by: 60)
    try journal.markOpened(acquired)
    #expect(try journal.collections().map(\.title) == ["Acquired", "Founders"])

    clock.advance(by: 60)
    try journal.addCollection(found("Lex Fridman"))
    #expect(try journal.collections().map(\.title) == ["Lex Fridman", "Acquired", "Founders"])
  }

  @Test func finishedShowsOnlyCollectionsWithEverySlotLogged() throws {
    let clock = FakeClock()
    let journal = try makeJournal(clock: clock)
    for title in ["Acquired", "Founders"] {
      try journal.addCollection(found(title))
      clock.advance(by: 60)
    }
    try journal.addCollection(found("Empty", minutes: []))
    try log("Acquired 1", of: "Acquired", in: journal)
    try log("Acquired 2", of: "Acquired", in: journal)
    try log("Founders 1", of: "Founders", in: journal)

    #expect(try journal.collections(.finished).map(\.title) == ["Acquired"])
    // A collection with nothing in it isn't finished.
    #expect(try journal.collections(.unfinished).map(\.title) == ["Empty", "Founders"])
  }

  @Test func percentIsOfHoursWhenEverySlotHasALength() {
    let progress = CollectionOverview.Progress(
      lit: 1, of: 3, litMinutes: 6240, ofMinutes: 16200, untimed: 0)
    #expect(progress.isByHours)
    #expect(progress.percent == 38)
  }

  @Test func percentIsOfItemsWhenASlotHasNoLength() {
    let progress = CollectionOverview.Progress(
      lit: 6, of: 14, litMinutes: 600, ofMinutes: 1200, untimed: 1)
    #expect(!progress.isByHours)
    #expect(progress.percent == 42)
  }

  /// Rounded down: 100 % only once everything is done.
  @Test func percentReachesAHundredOnlyWhenFinished() {
    let almost = CollectionOverview.Progress(
      lit: 199, of: 200, litMinutes: 0, ofMinutes: 0, untimed: 200)
    #expect(almost.percent == 99)
    let none = CollectionOverview.Progress(lit: 0, of: 0, litMinutes: 0, ofMinutes: 0, untimed: 0)
    #expect(none.percent == 0)
  }
}
