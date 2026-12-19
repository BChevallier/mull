import Foundation

@testable import JournalCore

/// Journals for tests: in memory, on a clock the test moves.

/// A clock the test controls, so "now" is deterministic.
final class FakeClock: @unchecked Sendable {
  var now: Date
  init(_ now: Date = Date(timeIntervalSince1970: 1_800_000_000)) { self.now = now }
  func advance(by seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

@MainActor
func makeJournal(clock: FakeClock = FakeClock()) throws -> Journal {
  try Journal(location: .inMemory, now: { clock.now })
}
