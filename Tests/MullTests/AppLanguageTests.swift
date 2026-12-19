import Foundation
import JournalCore
import Testing

@testable import Mull

/// The language picker in Settings: the app's own language, as System Settings would set it.
@Suite struct AppLanguageTests {
  /// A throwaway preferences domain standing in for the app's, and a throwaway file for the one
  /// it shares with the Safari extension.
  private func store() -> AppLanguage.Store {
    let domain = "AppLanguageTests-\(UUID().uuidString)"
    return AppLanguage.Store(
      defaults: UserDefaults(suiteName: domain)!, domain: domain,
      popover: PopoverLanguage(
        file: FileManager.default.temporaryDirectory.appendingPathComponent(domain)))
  }

  @Test func choosingALanguageSetsTheAppsOwnLanguage() {
    let store = store()

    AppLanguage.french.apply(to: store)

    #expect(store.ownLanguages == ["fr"])
    #expect(AppLanguage.current(in: store) == .french)
  }

  @Test func systemFollowsTheDevicesLanguagesAgain() {
    let store = store()
    AppLanguage.german.apply(to: store)

    AppLanguage.system.apply(to: store)

    #expect(store.ownLanguages == nil)
    #expect(AppLanguage.current(in: store) == .system)
  }

  @Test func choosingALanguageGivesItToTheSafariPopover() {
    let store = store()

    AppLanguage.german.apply(to: store)

    #expect(store.popover.code == "de")
  }

  @Test func systemLetsTheSafariPopoverFollowTheMacAgain() {
    let store = store()
    AppLanguage.french.apply(to: store)

    AppLanguage.system.apply(to: store)

    #expect(store.popover.code == nil)
  }

  /// A language chosen before the popover read it, or in System Settings, reaches it at launch.
  @Test func atLaunchTheChosenLanguageReachesTheSafariPopover() {
    let store = store()
    store.defaults.set(["fr"], forKey: AppLanguage.Store.key)

    AppLanguage.shareWithPopover(store)

    #expect(store.popover.code == "fr")
  }

  @Test func withNothingChosenItFollowsTheSystem() {
    #expect(AppLanguage.current(in: store()) == .system)
  }

  @Test func everyLanguageTheAppDeclaresCanBeChosen() {
    let declared = Bundle.main.object(forInfoDictionaryKey: "CFBundleLocalizations") as? [String]
    #expect(Set(AppLanguage.allCases.compactMap(\.code)) == Set(declared ?? []))
  }
}
