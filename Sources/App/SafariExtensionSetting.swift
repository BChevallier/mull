import Foundation

/// The rules behind Settings' Safari extension row (Mac), kept apart from the SafariServices
/// calls so they can be tested.
enum SafariExtensionSetting {
  /// The extension's bundle ID: the app's plus ".SafariExtension" (project.yml), so it follows
  /// whichever bundle ID the app was signed with.
  static func extensionID(appID: String) -> String { appID + ".SafariExtension" }

  /// Whether to explain "Allow unsigned extensions". Safari loads an extension without it only
  /// when the app comes from the App Store or TestFlight, and those copies carry a receipt;
  /// Xcode builds and Release builds passed around by hand don't.
  static func needsUnsignedHint(
    receipt: URL? = Bundle.main.appStoreReceiptURL,
    fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
  ) -> Bool {
    guard let receipt else { return true }
    return !fileExists(receipt)
  }

  /// What the row says about the extension. Safari may fail to answer (or not know the
  /// extension); the row then says so rather than showing nothing.
  enum State: Equatable {
    case on, off, unknown

    /// `isEnabled` is nil when Safari gave no answer.
    init(isEnabled: Bool?) {
      switch isEnabled {
      case true?: self = .on
      case false?: self = .off
      case nil: self = .unknown
      }
    }

    var text: LocalizedStringResource {
      switch self {
      case .on: "On"
      case .off: "Off"
      case .unknown: "Safari didn't say"
      }
    }
  }

  /// The message under the button after asking Safari to open its settings: nil when it
  /// opened, otherwise where to find the extension by hand.
  static func openMessage(error: (any Error)?) -> LocalizedStringResource? {
    guard error != nil else { return nil }
    return "Safari's settings couldn't be opened. Safari > Settings > Extensions."
  }
}
