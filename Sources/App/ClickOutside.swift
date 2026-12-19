import SwiftUI

extension View {
  /// Mac: a click in the window behind this sheet calls `close` (a Mac sheet otherwise ignores
  /// it). Clicks in the sheet, or in a window it opened (a file panel), don't. iPhone: nothing
  /// to do, a tap above the sheet already closes it.
  func closesOnClickOutside(_ close: @escaping () -> Void) -> some View {
    #if os(macOS)
      background(ClickOutside(close: close))
    #else
      self
    #endif
  }
}

#if os(macOS)
  import AppKit

  private struct ClickOutside: NSViewRepresentable {
    let close: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher(close: close) }

    func updateNSView(_ view: Watcher, context: Context) { view.close = close }

    /// Watches the app's clicks while it is in a window, which is the sheet.
    final class Watcher: NSView {
      var close: () -> Void
      private var monitor: Any?

      init(close: @escaping () -> Void) {
        self.close = close
        super.init(frame: .zero)
      }

      @available(*, unavailable)
      required init?(coder: NSCoder) { fatalError("not used") }

      override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
          [weak self] event in
          // The click only closes the sheet: the window behind ignores it anyway.
          guard let self, let parent = self.window?.sheetParent, event.window === parent else {
            return event
          }
          self.close()
          return nil
        }
      }
    }
  }
#endif
