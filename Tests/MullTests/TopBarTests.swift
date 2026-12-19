import JournalCore
import SwiftUI
import Testing

@testable import Mull

/// The Mac's top bar: the page starts under the window's hidden title strip, so nothing
/// clickable sits in it at rest; the bar shows once the page has scrolled under the strip.
@Suite struct TopBarTests {
  @Test func thePageStartsBelowTheStrip() {
    #expect(TopBarLayout.contentTop(strip: 32) == 32 + Theme.topBarGap)
    // A taller strip (a newer macOS) pushes the page down with it.
    #expect(TopBarLayout.contentTop(strip: 52) == 52 + Theme.topBarGap)
    // Full screen: no strip, only the gap.
    #expect(TopBarLayout.contentTop(strip: 0) == Theme.topBarGap)
  }

  @Test func theBarShowsOnlyWhileThePointerIsAtTheTop() {
    // Scrolled under the strip, with the pointer over it: shown.
    #expect(TopBarLayout.showsBar(scrolled: 40, pointer: 10, strip: 32))
    // Just below the strip still counts (the bar's edge is easy to overshoot).
    #expect(
      TopBarLayout.showsBar(scrolled: 40, pointer: 32 + Theme.topBarHoverMargin - 1, strip: 32))
    // Pointer lower in the page, or outside the window: hidden.
    #expect(!TopBarLayout.showsBar(scrolled: 40, pointer: 200, strip: 32))
    #expect(!TopBarLayout.showsBar(scrolled: 40, pointer: nil, strip: 32))
    // At the top there's nothing under the strip to cover, even with the pointer there.
    #expect(!TopBarLayout.showsBar(scrolled: 0, pointer: 10, strip: 32))
    // Full screen: no strip, no bar.
    #expect(!TopBarLayout.showsBar(scrolled: 40, pointer: 2, strip: 0))
  }

  @Test func theBarShowsOnceThePageScrollsUnderTheStrip() {
    #expect(!TopBarLayout.showsBar(scrolled: 0))
    // Rubber-banding past the top.
    #expect(!TopBarLayout.showsBar(scrolled: -40))
    #expect(TopBarLayout.showsBar(scrolled: 12))
    #expect(TopBarLayout.showsBar(scrolled: 3000))
  }
}

#if os(macOS)
  import AppKit

  /// The Library in a window like the app's (hidden title bar): a click on a tab switches it.
  @MainActor
  @Suite(.serialized) struct TopBarWindowTests {
    @Test func aClickOnATabSwitchesIt() async throws {
      let journal = try await sampleJournal()
      let navigation = Navigation(tab: .library)
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
        styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
        backing: .buffered, defer: false)
      window.titlebarAppearsTransparent = true
      window.titleVisibility = .hidden
      window.isReleasedWhenClosed = false
      window.contentView = NSHostingView(
        rootView: ContentView(journal: journal, lookup: Lookup(sources: []), navigation: navigation)
      )
      window.orderFront(nil)
      defer { window.close() }
      try await Task.sleep(for: .milliseconds(800))

      let strip = window.frame.height - window.contentLayoutRect.height
      #expect(strip > 0)
      // Halfway down the tab row, which starts where the page does.
      let row = TopBarLayout.contentTop(strip: strip) + 8
      #expect(row > strip)
      // Along the row from "mull" to the right: the first tab after the Library is Collections.
      for x in stride(from: 80, through: 400, by: 10) where navigation.tab == .library {
        try await click(window, at: NSPoint(x: CGFloat(x), y: window.frame.height - row))
      }
      #expect(navigation.tab == .collections)
    }

    private func click(_ window: NSWindow, at point: NSPoint) async throws {
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        NSApp.postEvent(event, atStart: false)
      }
      try await Task.sleep(for: .milliseconds(150))
    }
  }
#endif
