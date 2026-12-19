import Foundation

/// The Obsidian vault folder last exported to from the app, kept as a security-scoped bookmark
/// so the Shortcuts "Export vault" action can export there without asking for a folder.
enum LastVault {
  private static let key = "lastVaultBookmark"

  static func remember(_ folder: URL) {
    #if os(macOS)
      let options: URL.BookmarkCreationOptions = [.withSecurityScope]
    #else
      let options: URL.BookmarkCreationOptions = []
    #endif
    if let data = try? folder.bookmarkData(options: options) {
      UserDefaults.standard.set(data, forKey: key)
    }
  }

  static func resolve() -> URL? {
    guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
    var stale = false
    #if os(macOS)
      let options: URL.BookmarkResolutionOptions = [.withSecurityScope]
    #else
      let options: URL.BookmarkResolutionOptions = []
    #endif
    let url = try? URL(resolvingBookmarkData: data, options: options, bookmarkDataIsStale: &stale)
    if let url, stale { remember(url) }
    return url
  }
}
