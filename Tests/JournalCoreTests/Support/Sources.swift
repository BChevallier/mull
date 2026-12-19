import Foundation
import Testing

@testable import JournalCore

/// Recorded answers for the sources: fixtures, fake networks, fixed sources.

final class BundleToken {}

func fixture(_ name: String, extension ext: String = "json") throws -> Data {
  let url = try #require(
    Bundle(for: BundleToken.self).url(forResource: name, withExtension: ext),
    "Missing fixture \(name).\(ext)")
  return try Data(contentsOf: url)
}

/// Answers every request with fixed data, or fails, and remembers what was asked.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
  private let response: Result<Data, any Error>
  private let lock = NSLock()
  private var urls: [URL] = []
  /// Every URL asked for; safe when a source makes requests in parallel.
  var requested: [URL] { lock.withLock { urls } }

  init(_ data: Data) { response = .success(data) }
  init(failing error: any Error) { response = .failure(error) }

  func data(from url: URL) async throws -> Data {
    lock.withLock { urls.append(url) }
    return try response.get()
  }
}

struct Offline: Error {}

/// Answers by URL: the first route whose key is contained in the requested URL wins.
final class RoutingTransport: HTTPTransport, @unchecked Sendable {
  private let routes: [(String, Data)]
  private let lock = NSLock()
  private var urls: [URL] = []
  var requested: [URL] { lock.withLock { urls } }

  init(_ routes: [(String, Data)]) { self.routes = routes }

  func data(from url: URL) async throws -> Data {
    lock.withLock { urls.append(url) }
    guard let match = routes.first(where: { url.absoluteString.contains($0.0) }) else {
      throw Offline()
    }
    return match.1
  }
}

/// Runs `during` before each answer, as if something happened while the request was out.
final class InterruptedTransport: HTTPTransport, @unchecked Sendable {
  private let base: HTTPTransport
  private let during: @MainActor () -> Void

  init(base: HTTPTransport, during: @escaping @MainActor () -> Void) {
    self.base = base
    self.during = during
  }

  func data(from url: URL) async throws -> Data {
    await during()
    return try await base.data(from: url)
  }
}

/// A source that answers with fixed candidates, or fails.
struct FixedSource: MetadataSource {
  let result: Result<[Candidate], Offline>
  func search(_ text: String) async throws -> [Candidate] { try result.get() }
}
