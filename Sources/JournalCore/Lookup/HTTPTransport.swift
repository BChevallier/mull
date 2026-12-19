import Foundation

/// The only way sources reach the network, so tests can replay recorded responses instead.
public protocol HTTPTransport: Sendable {
  func data(from url: URL) async throws -> Data
}

public struct HTTPError: Error, Equatable {
  public let statusCode: Int
}

public struct URLSessionTransport: HTTPTransport {
  /// How mull names itself: Wikimedia's API asks for a contact and throttles clients without
  /// one. The contact is the project's public repository; nothing about the person using mull.
  public static let userAgent = "mull/1.0 (https://github.com/BChevallier/mull)"
  private let session: URLSession
  private let timeout: TimeInterval

  /// `timeout`: search answers within 8 s or not at all; building a collection may wait longer
  /// (Open Library takes up to 16 s).
  public init(session: URLSession = .shared, timeout: TimeInterval = 8) {
    self.session = session
    self.timeout = timeout
  }

  public func data(from url: URL) async throws -> Data {
    var request = URLRequest(url: url, timeoutInterval: timeout)
    request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
    let (data, response) = try await session.data(for: request)
    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
      throw HTTPError(statusCode: http.statusCode)
    }
    return data
  }
}
