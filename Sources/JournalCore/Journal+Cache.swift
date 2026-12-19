import Foundation

/// What the journal works out from the store for views (the collections with their lit slots,
/// the Library's sections), kept until the store changes or the minute turns: views ask again
/// on every redraw, and working it out again each time made scrolling stutter.
@MainActor final class DerivedCache {
  struct Key: Equatable {
    /// `Journal.changes`: bumped by every save.
    let changes: Int
    /// Saved for later, highlights and their windows depend on the time; to the minute is fine.
    let minute: Int
  }

  struct GalleryKey: Hashable {
    let columns: Int
    let mediaType: MediaType?
  }

  private var key: Key?
  var logged: LoggedIndex?
  var collections: [CollectionOverview]?
  var collection: [UUID: CollectionOverview?] = [:]
  var galleries: [GalleryKey: [GallerySection]] = [:]
  /// `items(mediaType:)`, by medium (`nil`: all).
  var items: [MediaType?: [LoggedItem]] = [:]
  /// How often each tag is used.
  var tagCounts: [String: Int]?

  /// Forgets everything once the store or the minute changed.
  func check(_ current: Key) {
    guard current != key else { return }
    key = current
    logged = nil
    collections = nil
    collection = [:]
    galleries = [:]
    items = [:]
    tagCounts = nil
  }
}

extension Journal {
  /// The cache, emptied first if the store or the minute changed since it was filled.
  var derived: DerivedCache {
    derivedCache.check(
      DerivedCache.Key(changes: changes, minute: Int(now().timeIntervalSince1970 / 60)))
    return derivedCache
  }
}
