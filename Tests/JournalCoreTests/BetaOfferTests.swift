import Foundation
import Testing

@testable import JournalCore

/// The free beta: free until 31 January 2027 (the user's own calendar day), then €5.
@Suite struct BetaOfferTests {
  private func day(_ text: String, in zone: String = "Europe/Paris") -> (Date, Calendar) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    let parts = text.split(separator: "-").map { Int($0)! }
    let noon = calendar.date(
      from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))!
    return (noon, calendar)
  }

  @Test(arguments: [
    ("2026-12-09", true), ("2027-01-31", true), ("2027-02-01", false), ("2028-01-31", false),
  ])
  func theOfferShowsThroughTheLastFreeDay(today: String, on: Bool) {
    let (now, calendar) = day(today)

    #expect(BetaOffer.isOn(today: now, calendar: calendar) == on)
  }

  /// Late on 31 January is still the last free day where the user is, whatever UTC says.
  @Test func theLastDayEndsAtTheUsersMidnight() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let lateEvening = calendar.date(
      from: DateComponents(year: 2027, month: 1, day: 31, hour: 23, minute: 30))!

    #expect(BetaOffer.isOn(today: lateEvening, calendar: calendar))
  }

  @Test func feedbackDraftCarriesTheVersion() throws {
    let url = try #require(
      BetaOffer.feedbackURL(version: "1.0 (7)", system: "iOS 27.2"))
    let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

    #expect(parts.scheme == "mailto")
    #expect(parts.path == BetaOffer.feedbackAddress)
    let subject = parts.queryItems?.first { $0.name == "subject" }?.value
    let body = parts.queryItems?.first { $0.name == "body" }?.value ?? ""
    #expect(subject == "mull feedback")
    #expect(body.contains("mull 1.0 (7)"))
    #expect(body.contains("iOS 27.2"))
  }
}
