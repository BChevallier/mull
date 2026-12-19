import JournalCore
import SwiftUI
import Testing

@testable import Mull

#if os(macOS)
  import AppKit

  /// ⌘+ and ⌘− rebuild the window's content (`.id(zoom)` in `WindowRoot`). Scrolled down, with
  /// something selected, the Library and a wall come back to where they were, not to the top.
  @MainActor
  @Suite(.serialized) struct ZoomScrollTests {
    @Test func zoomKeepsTheLibraryWhereItWas() async throws {
      // Five entries a month over 30 months, as a real Library: many sections, built lazily.
      let clock = Clock()
      let journal = try Journal(location: .inMemory, now: { clock.date })
      for number in 0..<150 {
        clock.date = Date(timeIntervalSinceNow: -Double(150 - number) * 6 * 86_400)
        _ = try journal.logItem(title: "Entry \(number)", mediaType: .book)
      }
      clock.date = Date()
      let navigation = Navigation(tab: .library)
      try await expectZoomKeepsScroll(journal: journal, navigation: navigation) {
        navigation.selection = try journal.items()[60].id
      }
    }

    @Test func zoomKeepsAWallWhereItWas() async throws {
      let (journal, id, _) = try await RenderTests.wall()
      let slots = try #require(try journal.collection(id)).slots
      let navigation = Navigation(tab: .collections)
      navigation.openWall = id
      try await expectZoomKeepsScroll(journal: journal, navigation: navigation) {
        navigation.wallPlace.selected = slots[100].id
      }
    }

    /// Scrolls 3,000 pt down, selects, zooms in a step: the scroll stays near where it was.
    private func expectZoomKeepsScroll(
      journal: Journal, navigation: Navigation, select: () throws -> Void
    ) async throws {
      UserDefaults.standard.removeObject(forKey: Zoom.key)
      defer { UserDefaults.standard.removeObject(forKey: Zoom.key) }
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820), styleMask: [.titled],
        backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = NSHostingView(
        rootView: ZoomingRoot(journal: journal, navigation: navigation))
      window.orderFront(nil)
      defer { window.close() }
      try await Task.sleep(for: .milliseconds(800))

      let scroller = try #require(mainScrollView(in: window))
      scroller.contentView.scroll(to: NSPoint(x: 0, y: 3000))
      scroller.reflectScrolledClipView(scroller.contentView)
      try await Task.sleep(for: .milliseconds(500))
      try select()
      try await Task.sleep(for: .milliseconds(800))
      let before = scroller.contentView.bounds.origin.y
      #expect(before > 2000)

      UserDefaults.standard.set(1.1, forKey: Zoom.key)
      try await Task.sleep(for: .milliseconds(1500))
      let after = try #require(mainScrollView(in: window)).contentView.bounds.origin.y
      #expect(after > before * 0.7)
    }

    /// The tallest scroll view: the Library's or the wall's, not a field's or a pane's.
    private func mainScrollView(in window: NSWindow) -> NSScrollView? {
      func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
      return all(window.contentView!).compactMap { $0 as? NSScrollView }
        .max { $0.documentView?.frame.height ?? 0 < $1.documentView?.frame.height ?? 0 }
    }
  }

  private final class Clock: @unchecked Sendable {
    var date = Date()
  }

  /// What `WindowRoot` does, with a navigation the test can reach.
  private struct ZoomingRoot: View {
    let journal: Journal
    let navigation: Navigation
    @AppStorage(Zoom.key) private var zoom = 1.0

    var body: some View {
      ContentView(journal: journal, navigation: navigation).id(zoom)
    }
  }
#endif
