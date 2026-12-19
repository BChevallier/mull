import Foundation
import Testing

@testable import JournalCore

/// Wikimedia (and polite APIs in general) ask clients to name themselves with a contact, and
/// throttle those that don't. The contact is the project's public repository, nothing personal.
@Suite struct UserAgentTests {
  @Test func requestsNameMullWithItsRepository() {
    #expect(URLSessionTransport.userAgent == "mull/1.0 (https://github.com/BChevallier/mull)")
  }
}
