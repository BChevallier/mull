import Foundation
import JournalCore

/// The app's own language, chosen in Settings (for trying the translations). It writes the same
/// per-app preference as System Settings' language list, so both stay in step; it applies the
/// next time mull opens. The Safari popover gets the choice too, through the container the
/// app shares with the extension: it speaks the new language the next time it opens.
enum AppLanguage: String, CaseIterable, Identifiable {
  case system, english, french, german

  var id: Self { self }

  /// The language code, `nil` for "follow the system".
  var code: String? {
    switch self {
    case .system: nil
    case .english: "en"
    case .french: "fr"
    case .german: "de"
    }
  }

  /// Each language in its own name, so it can be found whatever the current language.
  var name: String {
    switch self {
    case .system: String(localized: "System")
    case .english: "English"
    case .french: "Français"
    case .german: "Deutsch"
    }
  }

  /// Where the choice lives: the app's own preferences, not the system-wide language list.
  struct Store {
    static let key = "AppleLanguages"
    var defaults: UserDefaults = .standard
    var domain: String = Bundle.main.bundleIdentifier ?? "eu.knightheaven.mull"
    /// Where the Safari extension reads the choice.
    var popover: PopoverLanguage = .macShared

    /// The app's own languages, ignoring the system's (which `UserDefaults` would fall back to).
    var ownLanguages: [String]? {
      defaults.persistentDomain(forName: domain)?[Self.key] as? [String]
    }
  }

  /// The language this run of mull opened in (read once, as the system reads it at launch).
  static let openedIn = current()

  static func current(in store: Store = Store()) -> AppLanguage {
    guard let first = store.ownLanguages?.first else { return .system }
    return allCases.first { $0.code == first } ?? .system
  }

  func apply(to store: Store = Store()) {
    if let code {
      store.defaults.set([code], forKey: Store.key)
    } else {
      store.defaults.removeObject(forKey: Store.key)
    }
    store.popover.share(code)
  }

  /// Gives the popover the current choice: at launch, so one made before the popover read it,
  /// or in System Settings' language list, reaches it too.
  static func shareWithPopover(_ store: Store = Store()) {
    store.popover.share(current(in: store).code)
  }
}
