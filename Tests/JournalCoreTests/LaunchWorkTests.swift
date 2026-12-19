import Testing

@testable import JournalCore

/// The startup lookups go to the network: a window rebuilt at a new zoom, or a second window,
/// must not start them again.
@MainActor
@Suite struct LaunchWorkTests {
  @Test func runsOnceHoweverOftenTheWindowIsRebuilt() async throws {
    let journal = try makeJournal()
    let runs = Counter()

    for _ in 0..<3 {
      await journal.onceAtLaunch { runs.count += 1 }
    }

    #expect(runs.count == 1)
  }

  @Test func aSecondWindowDoesNotStartItWhileTheFirstIsStillRunning() async throws {
    let journal = try makeJournal()
    let runs = Counter()

    // The first window's work pauses mid-way; the second window asks meanwhile.
    let first = Task {
      await journal.onceAtLaunch {
        runs.started = true
        runs.count += 1
        await Task.yield()
      }
    }
    while !runs.started { await Task.yield() }
    let second = Task { await journal.onceAtLaunch { runs.count += 1 } }
    _ = await (first.value, second.value)

    #expect(runs.count == 1)
  }

  @Test func aWindowAskingLaterWaitsUntilTheWorkIsDone() async throws {
    let journal = try makeJournal()
    let runs = Counter()

    let first = Task {
      await journal.onceAtLaunch {
        runs.started = true
        await Task.yield()
        runs.count += 1
      }
    }
    while !runs.started { await Task.yield() }
    await journal.onceAtLaunch {}

    #expect(runs.count == 1)
    await first.value
  }

  @Test func aRebuiltWindowDoesNotCancelTheWork() async throws {
    let journal = try makeJournal()
    let runs = Counter()

    // The window that started the work is rebuilt (its task cancelled) before the work ends.
    let first = Task {
      await journal.onceAtLaunch {
        runs.started = true
        await Task.yield()
        if !Task.isCancelled { runs.count += 1 }
      }
    }
    while !runs.started { await Task.yield() }
    first.cancel()
    await journal.onceAtLaunch {}

    #expect(runs.count == 1)
  }

  @Test func eachJournalRunsItsOwn() async throws {
    let runs = Counter()

    try await makeJournal().onceAtLaunch { runs.count += 1 }
    try await makeJournal().onceAtLaunch { runs.count += 1 }

    #expect(runs.count == 2)
  }
}

@MainActor private final class Counter {
  var count = 0
  var started = false
}
