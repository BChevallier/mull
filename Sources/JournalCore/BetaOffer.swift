import Foundation

/// The launch deal: mull is free until 31 January 2027, then €5, and whoever downloads it before
/// then never pays (Apple keeps it for them; no entitlement code). The app only shows the deal,
/// once, at first launch, until the beta ends (no countdown: it would only add pressure).
public enum BetaOffer {
  /// The last free day.
  static let lastFreeDay = DateComponents(year: 2027, month: 1, day: 31)

  /// Where "Send feedback" writes to: a dedicated address, never the developer's own.
  public static let feedbackAddress = "mull.retread451@passmail.com"

  /// Whether the price screen still shows: through 31 January, the user's own calendar day.
  public static func isOn(today: Date, calendar: Calendar = .current) -> Bool {
    guard let last = calendar.date(from: lastFreeDay) else { return false }
    return calendar.startOfDay(for: today) <= calendar.startOfDay(for: last)
  }

  /// A mail draft to the feedback address, with the app version and system filled in.
  public static func feedbackURL(version: String, system: String) -> URL? {
    var parts = URLComponents()
    parts.scheme = "mailto"
    parts.path = feedbackAddress
    parts.queryItems = [
      URLQueryItem(name: "subject", value: "mull feedback"),
      URLQueryItem(name: "body", value: "\n\n—\nmull \(version) · \(system)"),
    ]
    return parts.url
  }
}
