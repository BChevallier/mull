import JournalCore
import SwiftUI
import Testing

@testable import Mull

#if os(macOS)
  import AppKit

  /// A keystroke in a takeaway redraws quickly on a journal of a realistic size (800 entries,
  /// 12 collections of 80): it used to redraw the Library or the wall from the whole journal,
  /// 270 ms and 450 ms a keystroke. The limit is loose so a busy machine doesn't fail it.
  @MainActor
  @Suite(.serialized) struct TypingLagTests {
    private static let limit = 50.0

    private func bigJournal() throws -> (Journal, [UUID]) {
      let journal = try Journal(location: .inMemory)
      for n in 0..<800 {
        _ = try journal.logItem(
          Candidate(
            title: "Title \(n)", creator: "Creator \(n % 60)",
            mediaType: n % 3 == 0 ? .book : .film, year: 2000, coverURL: nil, sourceURL: nil,
            externalID: "x:\(n)"))
      }
      let walls = try (0..<12).map { c in
        try journal.addCollection(
          FoundCollection(
            kind: .author, title: "Creator \(c)", sourceID: "wikidata:\(c)",
            slots: (0..<80).map {
              CollectionSlot(id: "x:\($0 * 7 + c)", title: "Title \($0 * 7 + c)", mediaType: .book)
            }))
      }
      return (journal, walls)
    }

    private func window(_ journal: Journal, _ navigation: Navigation) async throws -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820), styleMask: [.titled],
        backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = NSHostingView(
        rootView: ContentView(journal: journal, navigation: navigation))
      window.orderFront(nil)
      try await Task.sleep(for: .milliseconds(800))
      return window
    }

    /// Milliseconds per step (the change and the redraw it causes) over 20: the median, what
    /// steady typing feels like, and the worst, a one-off hitch (the first words of a takeaway
    /// redraw everything once, for its gold frame).
    private func timePerStep(_ window: NSWindow, _ step: (Int) throws -> Void) async throws
      -> (median: Double, worst: Double)
    {
      var times: [Double] = []
      for n in 0..<20 {
        let start = Date()
        try step(n)
        await Task.yield()
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        times.append(Date().timeIntervalSince(start) * 1000)
      }
      let sorted = times.sorted()
      return (sorted[sorted.count / 2], sorted.last ?? 0)
    }

    private func type(into item: UUID, _ journal: Journal) -> (Int) throws -> Void {
      { n in
        var reflection = try journal.savedReflection(for: item)
        let index = try #require(reflection.fields.firstIndex { $0.kind == .takeaway })
        reflection.fields[index].answer = String(repeating: "a", count: n + 1)
        try journal.saveReflection(reflection, for: item)
      }
    }

    @Test func typingWithTheLibraryOpen() async throws {
      let (journal, _) = try bigJournal()
      let item = try journal.items()[3].id
      let window = try await window(journal, Navigation(tab: .library, selection: item))
      defer { window.close() }

      let ms = try await timePerStep(window, type(into: item, journal))

      #expect(
        ms.median < Self.limit, "keystroke, Library: \(Int(ms.median)) ms, worst \(Int(ms.worst))")
    }

    @Test func typingOnAWall() async throws {
      let (journal, walls) = try bigJournal()
      let navigation = Navigation(tab: .collections)
      navigation.openWall = walls[0]
      let slot = try #require(try journal.collection(walls[0])?.slots.first { $0.isLit })
      navigation.wallPlace.selected = slot.id
      let window = try await window(journal, navigation)
      defer { window.close() }

      let ms = try await timePerStep(window, type(into: try #require(slot.entryID), journal))

      #expect(
        ms.median < Self.limit, "keystroke, wall: \(Int(ms.median)) ms, worst \(Int(ms.worst))")
    }
  }
#endif
