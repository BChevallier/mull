import JournalCore
import SwiftUI

/// "Added to … · Undo", "Removed from … · Undo" or "Already in …", floating at the bottom of a
/// wall or the window.
struct UndoToast: View {
  let addition: SlotAddition
  let undo: () -> Void

  var body: some View {
    HStack(spacing: 14) {
      addition.summary.lineLimit(1).foregroundStyle(Theme.ink)
      if addition.outcome != .alreadyThere {
        Button("Undo", action: undo)
          .buttonStyle(.plain).font(Theme.sans(13, .semibold)).foregroundStyle(Theme.gold)
      }
    }
    .font(Theme.sans(13))
    .padding(.horizontal, 16).padding(.vertical, 10)
    .background(Theme.raised, in: Capsule())
    .overlay(Capsule().strokeBorder(Theme.line))
    .shadow(color: Theme.shadow, radius: 12, y: 4)
  }
}

extension SlotAddition {
  /// "Added to Want to", "Removed from …" or "Already in …".
  var summary: Text {
    let name = isWantTo ? String(localized: "Want to") : collection
    return switch outcome {
    case .added, .restored: Text("Added to \(name)")
    case .removed: Text("Removed from \(name)")
    case .alreadyThere: Text("Already in \(name)")
    }
  }
}

/// The window's toast for "Add to…" choices made outside the search field (a Library card, an
/// entry's pane), which has its own row. One at a time; each new one starts the wait again.
@Observable final class UndoToasts {
  private(set) var current: SlotAddition?
  /// Bumped by every `show`, so the same addition twice still restarts the wait.
  private(set) var shown = 0

  func show(_ addition: SlotAddition) {
    current = addition
    shown += 1
  }

  func dismiss() { current = nil }
}

extension View {
  /// Shows `toasts`' current one at the bottom for 6 s; Undo takes the change back.
  func undoToasts(_ toasts: UndoToasts, journal: Journal) -> some View {
    modifier(UndoToastHost(toasts: toasts, journal: journal))
  }
}

private struct UndoToastHost: ViewModifier {
  let toasts: UndoToasts
  let journal: Journal

  func body(content: Content) -> some View {
    content
      .overlay(alignment: .bottom) {
        if let addition = toasts.current {
          UndoToast(addition: addition) {
            try? journal.undo(addition)
            toasts.dismiss()
          }
          .padding(.bottom, 24)
          .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .animation(.easeOut(duration: 0.2), value: toasts.current)
      .task(id: toasts.shown) {
        guard toasts.current != nil else { return }
        try? await Task.sleep(for: .seconds(6))
        if !Task.isCancelled { toasts.dismiss() }
      }
      .environment(toasts)
  }
}
