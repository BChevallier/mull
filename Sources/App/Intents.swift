import AppIntents
import JournalCore
import OSLog

/// The one journal the app and its Shortcuts actions share.
@MainActor
enum SharedJournal {
  static let journal = Result {
    let journal = try Journal(
      location: MullApp.storeLocation, iCloudContainer: MullApp.iCloudContainer)
    CoverStore.shared.setOwnCoversFolder(journal.ownCoversFolder)
    // Counts only, nothing written: `log show --predicate 'subsystem == "mull"'`.
    let count = (try? journal.items().count) ?? -1
    Logger(subsystem: "mull", category: "store")
      .notice("Journal opened with \(count) entries")
    return journal
  }
}

/// "Log in mull": adds what you just finished. A link is resolved to its title first.
struct LogItemIntent: AppIntent {
  static let title: LocalizedStringResource = "Log item"
  static let description = IntentDescription("Adds something you just finished to mull.")

  @Parameter(title: "What did you just finish?")
  var text: String

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    let journal = try SharedJournal.journal.get()
    // Only a link is looked up: typed text is logged as typed, so it isn't sent to every
    // search service for nothing.
    let result = LinkResolver.url(from: text) != nil ? await Lookup.live.search(text) : nil
    let item: LoggedItem
    if let result, result.isLink, let hit = result.candidates.first {
      guard !hit.isShow else {
        return .result(
          dialog: "“\(hit.title)” is a whole show. Open mull to collect it or log one episode.")
      }
      item = try journal.logItem(hit)
    } else {
      item = try journal.logItem(title: text)
    }
    return .result(dialog: "Logged “\(item.title)”. Open mull to reflect on it.")
  }
}

/// "Search mull": titles of matching items, newest first.
struct SearchJournalIntent: AppIntent {
  static let title: LocalizedStringResource = "Search journal"
  static let description = IntentDescription(
    "Finds items by title, creator, tag or what you wrote.")

  @Parameter(title: "Search for")
  var query: String

  @MainActor
  func perform() async throws -> some IntentResult & ReturnsValue<[String]> & ProvidesDialog {
    let titles = try SharedJournal.journal.get().search(query).map(\.title)
    let summary =
      titles.isEmpty
      ? String(localized: "Nothing found.") : titles.prefix(5).joined(separator: ", ")
    return .result(value: titles, dialog: "\(summary)")
  }
}

/// "Export mull to Obsidian": updates the vault last exported to from the app.
struct ExportVaultIntent: AppIntent {
  static let title: LocalizedStringResource = "Export vault"
  static let description = IntentDescription(
    "Updates your Obsidian vault with everything in mull.")

  @MainActor
  func perform() async throws -> some IntentResult & ProvidesDialog {
    guard let folder = LastVault.resolve() else {
      return .result(
        dialog: "Export to Obsidian once from mull first, so it knows which vault to use.")
    }
    let access = folder.startAccessingSecurityScopedResource()
    defer { if access { folder.stopAccessingSecurityScopedResource() } }
    let changes = try VaultWriter.export(try SharedJournal.journal.get().exportVault(), to: folder)
    return .result(
      dialog: "Exported to \(folder.lastPathComponent), \(changes.count) notes updated.")
  }
}

struct MullShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: LogItemIntent(), phrases: ["Log in \(.applicationName)"],
      shortTitle: "Log item", systemImageName: "plus")
    AppShortcut(
      intent: SearchJournalIntent(), phrases: ["Search \(.applicationName)"],
      shortTitle: "Search journal", systemImageName: "magnifyingglass")
    AppShortcut(
      intent: ExportVaultIntent(), phrases: ["Export \(.applicationName) to Obsidian"],
      shortTitle: "Export vault", systemImageName: "square.and.arrow.up")
  }
}
