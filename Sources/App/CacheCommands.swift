import JournalCore
import SwiftUI

/// "Clear Cache" in the app menu: empties the cover cache (and the web cache the
/// downloads went through), then fetches every cover again so the gallery fills straight back.
struct CacheCommands: Commands {
  let journal: Journal?

  var body: some Commands {
    CommandGroup(after: .appSettings) {
      Button("Clear Cache") { Task { await clearCoverCache(journal) } }
    }
  }
}

/// Empties the cover and web caches, then fetches every cover again. Used by the Mac menu
/// command and the iPhone header menu.
@MainActor func clearCoverCache(_ journal: Journal?) async {
  await CoverStore.shared.clear()
  URLCache.shared.removeAllCachedResponses()
  let covers = ((try? journal?.items()) ?? []).compactMap(\.coverURL)
  await CoverStore.shared.prefetch(covers)
}
