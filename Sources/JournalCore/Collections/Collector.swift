import Foundation
import Observation

/// Gathers the collections the add field offered. Each shows as collecting while its
/// sources answer; nothing is kept until it's built, so a failed one is simply collected again.
@MainActor
@Observable
public final class Collector {
  /// Why an offer isn't on the Collections tab.
  public enum Failure: Equatable, Sendable {
    /// Its sources gave nothing clean: trying again won't help.
    case nothingToCollect
    /// A source didn't answer: trying again may.
    case unavailable
  }

  /// Being gathered right now, in the order chosen.
  public private(set) var collecting: [CollectionOffer] = []
  private var failures: [CollectionOffer: Failure] = [:]

  @ObservationIgnored private let journal: Journal
  @ObservationIgnored private let build: (CollectionOffer) async throws -> FoundCollection?

  public init(
    journal: Journal,
    build: @escaping (CollectionOffer) async throws -> FoundCollection? = {
      try await CollectionEngine().collect($0)
    }
  ) {
    self.journal = journal
    self.build = build
  }

  public func failure(of offer: CollectionOffer) -> Failure? { failures[offer] }

  /// The offers that failed most recently, with why.
  public var failed: [(offer: CollectionOffer, failure: Failure)] {
    failures.map { ($0.key, $0.value) }.sorted { $0.offer.title < $1.offer.title }
  }

  /// Builds the collection and keeps it, unless it's already kept or being gathered.
  public func collect(_ offer: CollectionOffer) async {
    guard !collecting.contains(offer),
      (try? journal.hasCollection(sourceID: offer.collectionSourceID)) != true
    else { return }
    failures[offer] = nil
    collecting.append(offer)
    defer { collecting.removeAll { $0 == offer } }
    do {
      guard let found = try await build(offer) else {
        failures[offer] = .nothingToCollect
        return
      }
      try journal.addCollection(found)
    } catch {
      failures[offer] = .unavailable
    }
  }
}
