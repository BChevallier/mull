import JournalCore
import SwiftUI

/// How a × removes something: one click when it's empty,
/// a 0.7 s hold when it has content, so a stray click never deletes something written.
enum Removal: Equatable {
  case click
  case hold

  static let holdDuration: Double = 0.7
}

enum RemovalRule {
  /// A pane field with content (`ReflectionField.hasContent`) takes the hold.
  static func removal(for field: ReflectionField) -> Removal {
    field.hasContent ? .hold : .click
  }

  /// Tags are labels, not writing: always one click.
  static let removalForTag = Removal.click

  /// A title in a collection is held to take it out, so a stray click on its × never does.
  static let removalForSlot = Removal.hold

  /// Template fields have no answers; one with its own prompt counts as content.
  static func removal(forTemplateField field: ReflectionField) -> Removal {
    let prompt = (field.prompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    return prompt.isEmpty ? .click : .hold
  }

  static func removal(for session: Session) -> Removal {
    let labelled = !session.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    let wrote = session.reflection.fields.contains {
      !$0.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    return labelled || wrote ? .hold : .click
  }
}

/// The collapsible "Search your library": open while focused or holding text.
enum LibrarySearchRule {
  static func staysOpen(text: String, isFocused: Bool) -> Bool {
    isFocused || !text.isEmpty
  }
}

/// The one × used everywhere something can be removed. On a Mac it's hidden unless its row is
/// hovered or focused (`isHovered`); on touch it's always there (`InputStyle`). With `.hold`, a ring fills over 0.7 s while pressed; letting go early cancels.
struct RemoveButton: View {
  let removal: Removal
  let isHovered: Bool
  let action: () -> Void
  @State private var progress: CGFloat = 0
  @State private var confirming = false

  var body: some View {
    Group {
      switch removal {
      case .click:
        Button(action: action) { glyph }.buttonStyle(.plain)
      case .hold:
        glyph
          .overlay { HoldRing(progress: progress).padding(2) }
          .holdToFill($progress, perform: action)
          .help(Text("Hold to remove"))
      }
    }
    .foregroundStyle(Theme.faint)
    .opacity(isVisible ? style.removeOpacity : 0)
    .allowsHitTesting(isVisible)
    // One "Remove" button for VoiceOver, click or hold alike (the glyph alone reads "Close").
    .accessibilityElement(children: .ignore)
    .accessibilityAddTraits(.isButton)
    .accessibilityLabel(Text("Remove"))
    .accessibilityAction(named: Text("Remove")) {
      if removal == .hold { confirming = true } else { action() }
    }
    .confirmationDialog(
      Text("Remove this? What you wrote in it will be lost."), isPresented: $confirming
    ) {
      Button("Remove", role: .destructive, action: action)
    }
  }

  private var style: InputStyle { .current }
  private var isVisible: Bool { style.showsRemove(hovered: isHovered, focused: false) }

  private var glyph: some View {
    Image(systemName: "xmark").font(Theme.icon(10, .semibold))
      .frame(width: 24, height: 24)
      .contentShape(Rectangle().inset(by: -style.removeHitOutset))
  }
}

/// Delete an entry: a trash icon, held for 0.7 s while a gold ring fills; letting go cancels.
struct DeleteEntryButton: View {
  let action: () -> Void
  @State private var progress: CGFloat = 0
  @State private var confirming = false

  var body: some View {
    Image(systemName: "trash").font(Theme.icon(13))
      .frame(width: 30, height: 30)
      .foregroundStyle(progress > 0 ? Theme.ink : Theme.faint)
      .overlay { HoldRing(progress: progress) }
      .contentShape(Circle())
      .help(Text("Hold to delete this entry"))
      .holdToFill($progress, perform: action)
      .accessibilityElement()
      .accessibilityLabel(Text("Delete entry"))
      .accessibilityAddTraits(.isButton)
      .accessibilityAction { confirming = true }
      .confirmationDialog(
        Text("Delete this entry? Its reflection and sessions will be lost."),
        isPresented: $confirming
      ) {
        Button("Delete entry", role: .destructive, action: action)
      }
  }
}

/// Something held for 0.7 s to remove: `content` draws it with how far the hold is (0–1), for a
/// gold ring. Letting go early cancels; a short click does nothing (it doesn't reach a card
/// underneath). VoiceOver removes in one action.
struct HoldToRemove<Content: View>: View {
  let help: LocalizedStringKey
  let action: () -> Void
  @ViewBuilder let content: (CGFloat) -> Content
  @State private var progress: CGFloat = 0

  var body: some View {
    content(progress)
      .contentShape(Rectangle())
      .onTapGesture {}
      .holdToFill($progress, perform: action)
      .help(Text(help))
      .accessibilityElement(children: .ignore)
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(Text("Remove from collection"))
      .accessibilityAction { action() }
  }
}

extension View {
  /// Runs `action` after a `Removal.holdDuration` press. While pressed, `progress` fills from 0
  /// to 1 (at once with Reduce Motion); letting go early drops it back and cancels.
  func holdToFill(_ progress: Binding<CGFloat>, perform action: @escaping () -> Void)
    -> some View
  {
    modifier(HoldToFill(progress: progress, action: action))
  }
}

private struct HoldToFill: ViewModifier {
  @Binding var progress: CGFloat
  let action: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .onLongPressGesture(minimumDuration: Removal.holdDuration, maximumDistance: 24) {
        progress = 0
        action()
      } onPressingChanged: { pressing in
        if reduceMotion {
          progress = pressing ? 1 : 0
        } else {
          withAnimation(
            pressing ? .linear(duration: Removal.holdDuration) : .easeOut(duration: 0.15)
          ) { progress = pressing ? 1 : 0 }
        }
      }
  }
}

/// The gold ring filling around something held (`holdToFill`).
struct HoldRing: View {
  let progress: CGFloat
  var lineWidth: CGFloat = 2

  var body: some View {
    Circle().trim(from: 0, to: progress)
      .stroke(Theme.gold, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
      .rotationEffect(.degrees(-90))
  }
}

/// The × that closes a pane or sheet: a 44 pt target around a 14 pt glyph.
struct CloseButton: View {
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "xmark").font(Theme.icon(14, .semibold))
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(Theme.muted)
    .keyboardShortcut(.cancelAction)
    .accessibilityLabel(Text("Close"))
  }
}

/// "Remove from collection" in a slot's pane, logged or grey: held, like the ×, while a gold
/// ring fills around the icon.
struct RemoveFromCollectionButton: View {
  let remove: () -> Void

  var body: some View {
    HoldToRemove(help: "Hold to remove from collection", action: remove) { progress in
      Label {
        Text("Remove from collection")
      } icon: {
        Image(systemName: "minus.circle").overlay { HoldRing(progress: progress) }
      }
      .font(Theme.sans(13))
      .foregroundStyle(progress > 0 ? Theme.ink : Theme.muted)
    }
    .fixedSize()
  }
}
