import Foundation
import JournalCore

// Only in builds for checks: a release build has no exit() and no recorded replies.
#if DEBUG

  /// Used by scripts/check.sh: `MULL_LAUNCH_CHECK=1` runs the app's real startup work on a small
  /// journal, then exits 0. A crash fails the check; so does startup work that never finishes, or
  /// a refresh that adds nothing.
  ///
  /// The journal (a fresh file in the temporary folder) holds a podcast collection that is due for
  /// a refresh. Web requests get recorded replies from `MULL_LAUNCH_REPLIES` (the test fixtures
  /// folder), or fail as when offline. Before each reply the journal is re-read, as when the app
  /// comes forward while a refresh waits on the network (the launch crash of 7 Dec 2026).
  enum LaunchCheck {
    static let isOn = ProcessInfo.processInfo.environment["MULL_LAUNCH_CHECK"] == "1"

    /// How long startup may take before the check fails.
    static let timeout: TimeInterval = 120

    static let collection = FoundCollection(
      kind: .podcast, title: "Harry Potter and The Methods of Rationality Audiobook",
      sourceID: "itunes-show:1465181848",
      slots: [
        CollectionSlot(
          id: "launch-check", title: "Chapter 1: A Day of Very Low Probability",
          mediaType: .podcastEpisode, durationMinutes: 24)
      ])

    /// Recorded replies by the start of the URL they answer, after the scheme.
    static let replies: [(String, String)] = [
      ("itunes.apple.com/search", "itunes-shows-methods-of-rationality.json"),
      ("itunes.apple.com/lookup", "itunes-lookup-hpmor-episodes.json"),
      ("feed.podbean.com", "rss-hpmor-trimmed.xml"),
    ]

    /// The journal the app opens, written a month ago so its collection is due.
    @MainActor static let store: StoreLocation = {
      let folder = FileManager.default.temporaryDirectory
        .appending(path: "mull-launch-check-\(UUID().uuidString)")
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let location = StoreLocation.file(folder.appending(path: "Journal.store"))
      do {
        let monthAgo = Date().addingTimeInterval(-30 * 24 * 3600)
        let journal = try Journal(location: location, now: { monthAgo })
        _ = try journal.addCollection(collection)
      } catch {
        fail("couldn't write the journal: \(error)")
      }
      return location
    }()

    static func start() {
      guard isOn else { return }
      URLProtocol.registerClass(RecordedReplies.self)
      DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { fail("startup didn't finish") }
    }

    /// Called when the startup work is done.
    @MainActor static func finish(_ journal: Journal) {
      guard isOn else { return }
      let grown = ((try? journal.collections()) ?? []).first { $0.title == collection.title }
      guard let grown, grown.slots.count > collection.slots.count else {
        fail("the collection refresh added nothing")
      }
      print("launch check: startup finished, the collection has \(grown.slots.count) slots")
      exit(0)
    }

    static func fail(_ reason: String) -> Never {
      FileHandle.standardError.write(Data("launch check: \(reason)\n".utf8))
      exit(1)
    }
  }

  /// Answers each request with a recorded reply after a short wait, or fails it as when offline.
  private final class RecordedReplies: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
      DispatchQueue.main.async {
        MainActor.assumeIsolated { try? SharedJournal.journal.get().refresh() }
      }
      let reply = Self.reply(to: request.url)
      DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { [self] in
        guard let url = request.url, let reply,
          let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
        else {
          client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
          return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply)
        client?.urlProtocolDidFinishLoading(self)
      }
    }

    override func stopLoading() {}

    private static func reply(to url: URL?) -> Data? {
      guard let url, let folder = ProcessInfo.processInfo.environment["MULL_LAUNCH_REPLIES"]
      else { return nil }
      let address = (url.host() ?? "") + url.path()
      guard let file = LaunchCheck.replies.first(where: { address.hasPrefix($0.0) })?.1 else {
        return nil
      }
      return try? Data(contentsOf: URL(fileURLWithPath: folder).appending(path: file))
    }
  }
#else
  enum LaunchCheck {
    static let isOn = false
    @MainActor static var store: StoreLocation { .inMemory }
    static func start() {}
    @MainActor static func finish(_ journal: Journal) {}
  }
#endif
