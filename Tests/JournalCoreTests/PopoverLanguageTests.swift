import Foundation
import Testing

@testable import JournalCore

/// The language chosen in the app's Settings, kept where the Safari extension can read it.
@Suite struct PopoverLanguageTests {
  /// A throwaway file standing in for the one in the App Group's container.
  private func language() -> PopoverLanguage {
    PopoverLanguage(
      file: FileManager.default.temporaryDirectory
        .appendingPathComponent("PopoverLanguageTests-\(UUID().uuidString)")
        .appendingPathComponent("PopoverLanguage"))
  }

  @Test func aChosenLanguageIsReadBack() {
    let language = language()

    language.share("fr")

    #expect(language.code == "fr")
  }

  @Test func systemFollowsTheMacAgain() {
    let language = language()
    language.share("de")

    language.share(nil)

    #expect(language.code == nil)
  }

  @Test func withNothingSharedItFollowsTheMac() {
    #expect(language().code == nil)
  }

  /// The popover only has messages in its own languages; any other follows the Mac.
  @Test func aLanguageThePopoverDoesNotSpeakFollowsTheMac() {
    let language = language()

    language.share("ja")

    #expect(language.code == nil)
  }

  @Test func withoutASharedContainerItFollowsTheMac() {
    let language = PopoverLanguage(file: nil)

    language.share("fr")

    #expect(language.code == nil)
  }

  /// The languages the bridge passes on are exactly the popover's translation folders.
  @Test func itSpeaksTheLanguagesOfItsTranslationFolders() throws {
    let locales = URL(filePath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/SafariExtension/Resources/_locales")
    let folders = try FileManager.default.contentsOfDirectory(atPath: locales.path())
      .filter { !$0.hasPrefix(".") }

    #expect(Set(folders) == PopoverLanguage.spoken)
  }
}
