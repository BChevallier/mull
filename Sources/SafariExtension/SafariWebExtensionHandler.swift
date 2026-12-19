import AppKit
import JournalCore
import SafariServices

/// Passes the popover's messages to `SafariBridge` and its replies back. No logic of its own:
/// everything it does is tested through JournalCore.
final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
  func beginRequest(with context: NSExtensionContext) {
    let item = context.inputItems.first as? NSExtensionItem
    let message = item?.userInfo?[SFExtensionMessageKey] ?? [:]
    let request = (try? JSONSerialization.data(withJSONObject: message)) ?? Data()
    nonisolated(unsafe) let context = context
    Task { @MainActor in
      let reply = await Self.handle(request)
      let object = (try? JSONSerialization.jsonObject(with: reply)) ?? [:]
      // Only mull's own entry links: a reply can't make the extension open anything else.
      if let link = (object as? [String: Any])?["open"] as? String,
        let url = AppLink.openable(link)
      {
        NSWorkspace.shared.open(url)
      }
      let response = NSExtensionItem()
      response.userInfo = [SFExtensionMessageKey: object]
      context.completeRequest(returningItems: [response])
    }
  }

  /// A fresh journal and language per request, so they're always what the app wrote last.
  @MainActor
  private static func handle(_ request: Data) async -> Data {
    let language = PopoverLanguage.macShared.code
    do {
      let journal = try Journal(location: .macShared)
      return await SafariBridge(journal: journal, language: language).handle(request)
    } catch {
      return SafariBridge.journalUnavailable(language: language)
    }
  }
}
