import Foundation
import Testing

@testable import JournalCore

/// The collection yardstick: real collections, each with what a reasonable person
/// expects in it (Fixtures/collection-benchmark.json). Scores each as missing, extra and order,
/// and names every miss. Needs the network: runs only from `scripts/live-collections.sh`.
/// Never fails on the score. Ship bar: 90 % pass (nothing missing, at most one wrong extra, the
/// right order).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MULL_LIVE"] == "1"), .serialized)
struct CollectionBenchmark {
  struct Case: Decodable {
    let query: String
    let kind: CollectionKind
    let title: String
    let required: [[String]]
    let optional: [[String]]
    var minCount: Int?
    var maxCount: Int?
    /// Words no slot title may contain (another show mixed into a podcast's feed).
    var mustNotContain: [String]?
  }

  struct Score {
    var missing: [String] = []
    var extras: [String] = []
    var inOrder = true
    var countOK = true
    var passes: Bool { missing.isEmpty && extras.count <= 1 && inOrder && countOK }
  }

  static func score(_ found: FoundCollection?, against expected: Case) -> Score {
    var score = Score()
    let slots = found?.slots ?? []
    func matches(_ slot: CollectionSlot, _ aliases: [String]) -> Bool {
      let wanted = Set(aliases.map(TitleKey.of))
      return slot.titles.contains { title in
        wanted.contains(TitleKey.of(title))
          || (title.contains(": ") && !TitleKey.variants(title).isDisjoint(with: wanted))
      }
    }
    var positions: [Int] = []
    for entry in expected.required {
      if let index = slots.firstIndex(where: { matches($0, entry) }) {
        positions.append(index)
      } else {
        score.missing.append(entry[0])
      }
    }
    let episodeKinds: Set<CollectionKind> = [.podcast, .series]
    if !episodeKinds.contains(expected.kind) {
      score.extras = slots.filter { slot in
        !(expected.required + expected.optional).contains { matches(slot, $0) }
      }.map(\.title)
    }
    for word in expected.mustNotContain ?? [] {
      score.extras += slots.filter { $0.title.localizedCaseInsensitiveContains(word) }.map(\.title)
    }
    switch expected.kind {
    case .author, .director: score.inOrder = slots.allSatisfy { $0.year != nil }
    case .podcast: score.inOrder = true
    default: score.inOrder = positions == positions.sorted()
    }
    score.countOK =
      slots.count >= (expected.minCount ?? 1) && slots.count <= (expected.maxCount ?? .max)
    return score
  }

  @Test func scoreEveryCollection() async throws {
    let url = try #require(
      Bundle(for: BenchmarkToken.self).url(
        forResource: "collection-benchmark", withExtension: "json"))
    struct File: Decodable { let cases: [Case] }
    let cases = try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).cases
    let only = ProcessInfo.processInfo.environment["MULL_ONLY"].flatMap { $0.isEmpty ? nil : $0 }
    let engine = CollectionEngine(languages: ["en"])
    var passed: [CollectionKind: (Int, Int)] = [:]
    for expected in cases where only.map({ expected.query.contains($0) }) ?? true {
      let start = Date()
      var found: FoundCollection?
      do {
        found = try await engine.collect(expected.query, as: expected.kind)
      } catch {
        print("COLL error | \(expected.query) | \(error)")
      }
      let score = Self.score(found, against: expected)
      let seconds = Date().timeIntervalSince(start)
      var tally = passed[expected.kind] ?? (0, 0)
      tally.1 += 1
      if score.passes { tally.0 += 1 }
      passed[expected.kind] = tally
      let undated = found?.slots.filter { $0.year == nil }.map(\.title) ?? []
      print(
        "COLL \(score.passes ? "pass" : "MISS") | \(expected.kind.rawValue) | \(expected.query) "
          + "| \(found?.title ?? "nothing") | \(found?.slots.count ?? 0) slots "
          + "| \(String(format: "%.1f", seconds)) s"
          + (score.missing.isEmpty ? "" : " | missing: \(score.missing.joined(separator: " · "))")
          + (score.extras.isEmpty ? "" : " | extra: \(score.extras.joined(separator: " · "))")
          + (score.inOrder
            ? ""
            : " | out of order"
              + (undated.isEmpty ? "" : " (undated: \(undated.joined(separator: " · ")))"))
          + (score.countOK ? "" : " | count off"))
    }
    let total = passed.values.reduce((0, 0)) { ($0.0 + $1.0, $0.1 + $1.1) }
    for (kind, tally) in passed.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
      print("COLL \(kind.rawValue): \(tally.0)/\(tally.1)")
    }
    print("COLL score: \(total.0)/\(total.1) pass")
  }
}

private final class BenchmarkToken {}
