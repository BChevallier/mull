import JournalCore
import SwiftUI

/// Shown once per device at first launch while the beta lasts: mull is open source, and why it
/// becomes a one-time purchase on the App Store from 1 February 2027. No countdown anywhere: it would only add
/// pressure.
struct PriceScreen: View {
  let dismiss: () -> Void

  /// Where the code lives (public from launch).
  static let codeURL = URL(string: "https://github.com/BChevallier/mull")!
  /// Set once the screen was dismissed on this device.
  static let seenKey = "mull.seenPriceScreen"

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("mull is open source.")
        .font(Theme.sans(22, .bold))
        .accessibilityAddTraits(.isHeader)
      Text("You're free to read the code, change it and build it yourself.")
      Text(
        "Putting it on the App Store costs me money, though, so from 1 February 2027 mull will be a one-time purchase. If you download it before then, it's yours for free, updates included: you never pay."
      )
      Text("Cheers :)")
      HStack(spacing: 12) {
        Link("See the code", destination: Self.codeURL)
          .font(Theme.sans(14, .semibold))
          .foregroundStyle(Theme.gold)
        Spacer()
        Button("Continue", action: dismiss)
          .buttonStyle(GoldButtonStyle())
          .keyboardShortcut(.defaultAction)
      }
      .padding(.top, 8)
    }
    .font(Theme.sans(16))
    .foregroundStyle(Theme.ink)
    .fixedSize(horizontal: false, vertical: true)
    .padding(32)
    .frame(maxWidth: 460)
    .background(Theme.background)
  }

  /// Whether it should open now: the beta is on, it wasn't seen here, and no test or launch
  /// check is driving the app.
  static func shows(seen: Bool, today: Date = .now) -> Bool {
    !seen && BetaOffer.isOn(today: today) && !MullApp.isTestHost && !LaunchCheck.isOn
  }
}
