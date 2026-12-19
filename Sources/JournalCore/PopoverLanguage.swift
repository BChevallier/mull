import Foundation

/// The language the Safari popover speaks: the one chosen in the app's Settings. The extension
/// runs in its own process, whose language follows the Mac's, so the app leaves its choice in a
/// small file in the container it shares with the extension (the App Group's, beside the
/// journal) and the bridge passes it on. A file rather than shared preferences, which Apple
/// counts as a "required reason" API. `nil` means "follow the Mac's language".
public struct PopoverLanguage {
  static let fileName = "PopoverLanguage"
  /// The languages the popover has messages for (its `_locales`).
  static let spoken: Set<String> = ["en", "fr", "de"]

  private let file: URL?

  /// `file` holds the code; `nil` when there's nowhere shared to keep it.
  public init(file: URL?) {
    self.file = file
  }

  /// The Mac App Group's container, shared by the app and the Safari extension. None on iPhone
  /// (no extension) or in a build without a team.
  public static var macShared: PopoverLanguage {
    #if os(macOS)
      let folder = try? StoreLocation.macShared.storeURL().deletingLastPathComponent()
      return PopoverLanguage(file: folder?.appendingPathComponent(fileName))
    #else
      return PopoverLanguage(file: nil)
    #endif
  }

  /// The chosen language's code, `nil` to follow the Mac's (also for one the popover doesn't
  /// speak).
  public var code: String? {
    guard let file, let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
    let code = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return Self.spoken.contains(code) ? code : nil
  }

  /// Keeps the app's language for the popover; `nil` for "System". A failed write leaves the
  /// popover on the previous choice until the next launch writes it again.
  public func share(_ code: String?) {
    guard let file else { return }
    if let code, Self.spoken.contains(code) {
      try? FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? Data(code.utf8).write(to: file, options: .atomic)
    } else {
      try? FileManager.default.removeItem(at: file)
    }
  }
}
