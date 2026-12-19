import SwiftUI
import Testing

@testable import Mull

#if os(macOS)
  import AppKit

  /// A Mac sheet ignores clicks in the window behind it: the cover picker closes on one, as a
  /// popover would. Clicks in the picker itself, or in a window it opened (the file panel of
  /// "Choose image"), leave it open.
  @MainActor
  @Suite(.serialized) struct ClickOutsideTests {
    @Test func aClickInTheWindowBehindClosesThePicker() async throws {
      var closed = 0
      let (parent, sheet) = try await presented { closed += 1 }
      defer { close(parent, sheet) }

      try await click(in: parent)

      #expect(closed == 1)
    }

    @Test func aClickInThePickerOrAnotherWindowLeavesItOpen() async throws {
      var closed = 0
      let (parent, sheet) = try await presented { closed += 1 }
      let other = window()
      other.orderFront(nil)
      defer {
        other.close()
        close(parent, sheet)
      }

      try await click(in: sheet)
      try await click(in: other)

      #expect(closed == 0)
    }

    private func window() -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled],
        backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      return window
    }

    /// A window with a sheet whose content closes on a click outside it.
    private func presented(close: @escaping () -> Void) async throws -> (NSWindow, NSWindow) {
      let parent = window()
      parent.orderFront(nil)
      let sheet = window()
      sheet.contentView = NSHostingView(
        rootView: Color.clear.frame(width: 300, height: 200).closesOnClickOutside(close))
      parent.beginSheet(sheet, completionHandler: nil)
      try await Task.sleep(for: .milliseconds(500))
      return (parent, sheet)
    }

    private func close(_ parent: NSWindow, _ sheet: NSWindow) {
      parent.endSheet(sheet)
      parent.close()
    }

    private func click(in window: NSWindow) async throws {
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: NSPoint(x: 20, y: 20), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: 1))
        NSApp.postEvent(event, atStart: false)
      }
      try await Task.sleep(for: .milliseconds(300))
    }
  }
#endif
