import Synchronization

/// Remembers a pure function's answers, safely from any thread. Matching titles normalises the
/// same few hundred titles on every rebuild of the collections; this does each once. Emptied
/// when it grows past `limit`, so it never holds more than a working set.
final class Memo<Key: Hashable & Sendable, Value: Sendable>: Sendable {
  private let answers = Mutex<[Key: Value]>([:])
  private let limit: Int

  init(limit: Int = 20_000) {
    self.limit = limit
  }

  func value(_ key: Key, _ work: (Key) -> Value) -> Value {
    if let known = answers.withLock({ $0[key] }) { return known }
    let value = work(key)
    answers.withLock { answers in
      if answers.count >= limit { answers.removeAll(keepingCapacity: true) }
      answers[key] = value
    }
    return value
  }
}
