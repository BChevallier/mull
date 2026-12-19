import Foundation
import SwiftData

extension Journal {
  /// The current lookup pass. Pass 2 cleans imported titles and falls back to Apple Books for
  /// covers, so books that pass 1 couldn't fill are tried once more. Pass 3 finds the Apple
  /// Books page for covers taken from Apple without one (the store link next to the cover).
  static let enrichmentPass = 3

  /// Fills in books missing pages or a cover, one at a time with a pause between requests,
  /// once per pass. `source` (Open Library) gives pages, fiction and a cover; `coverFallback`
  /// (Apple Books) is asked for a cover when there's still none. Only empty fields are filled.
  /// A failed request leaves the book for next time.
  public func enrichBooks(
    using source: any MetadataSource, coverFallback: (any MetadataSource)? = nil,
    pause: Duration = .seconds(1)
  ) async {
    let book = MediaType.book.rawValue
    let pass = Self.enrichmentPass
    let pending =
      (try? context.fetch(
        FetchDescriptor<ItemRecord>(
          predicate: #Predicate { $0.mediaTypeRaw == book && $0.enrichmentVersion < pass })))?
      .filter {
        $0.pageCount == nil || $0.coverURLString == nil || $0.needsStorePageForCover
      }
      .map { (id: $0.id, title: Self.searchText(forBookTitle: $0.title), creator: $0.creator) }
      ?? []
    for (index, book) in pending.enumerated() {
      if index > 0 { try? await Task.sleep(for: pause) }
      let query = [book.title, book.creator ?? ""].joined(separator: " ")
      // Offline or a failing server: leave the book for next launch rather than give up on it.
      guard let hits = try? await source.search(query) else { continue }
      // Read after each wait: the journal may have been re-read meanwhile (the app came
      // forward), and a record from the old context is no longer saved. Gone: skip it.
      guard var record = try? itemRecord(book.id) else { continue }
      if let hit = hits.first(where: { Self.sameTitle($0.title, book.title) }) {
        if record.pageCount == nil { record.pageCount = hit.pageCount }
        if record.isFiction == nil { record.isFiction = hit.isFiction }
        if record.coverURLString == nil, let cover = hit.coverURL {
          record.coverURLString = cover.absoluteString
          record.coverPageURLString = hit.sourceURL?.absoluteString
        }
        try? recomputeLength(of: record)
      }
      if record.coverURLString == nil || record.needsStorePageForCover, let coverFallback {
        // Saved first, so a re-read during the next wait keeps what was just found.
        try? commit()
        // By title alone: imported author names are sometimes misspelled.
        let more = try? await coverFallback.search(book.title)
        guard let more, let fresh = try? itemRecord(book.id) else { continue }
        record = fresh
        if let match = more.first(where: {
          Self.sameTitle($0.title, book.title) && $0.coverURL != nil
        }) {
          record.coverURLString = match.coverURL?.absoluteString
          record.coverPageURLString = match.sourceURL?.absoluteString
        }
      }
      record.enrichmentVersion = pass
      try? commit()
    }
  }

  /// What to search for: imported titles lose a "Book - " prefix and a series tag such as
  /// "(Mistborn 1)".
  public nonisolated static func searchText(forBookTitle title: String) -> String {
    title
      .replacing(/^(?i:book|site)\s*-\s*/, with: "")
      .replacing(/\s*\([^)]*\)\s*$/, with: "")
      .trimmingCharacters(in: .whitespaces)
  }

  /// Sets or clears a book's fiction flag by hand.
  public func setFiction(of itemID: UUID, to isFiction: Bool?) throws {
    try itemRecord(itemID).isFiction = isFiction
    try commit()
  }

  /// Titles match when one contains the other, ignoring case and punctuation
  /// ("Mistborn: The Final Empire" ~ "The Final Empire").
  static func sameTitle(_ a: String, _ b: String) -> Bool {
    func plain(_ text: String) -> String {
      String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
    let (x, y) = (plain(a), plain(b))
    guard !x.isEmpty, !y.isEmpty else { return false }
    // Very short titles ("It") must match exactly, or they'd match almost anything.
    guard min(x.count, y.count) >= 5 else { return x == y }
    return x.contains(y) || y.contains(x)
  }
}
