import JournalCore
import SwiftUI

/// What a slot on a wall can do besides opening, in the grid and the list alike: it's taken
/// out by holding its × (on hover on a Mac), a swipe left on iPhone, or the right-click or
/// long-press menu, and in collections put in order by hand it's dragged onto another slot to
/// take its place.
struct SlotActions: ViewModifier {
  let slotID: UUID
  /// Where the Mac's × sits: the card's corner, or the row's end.
  let removeAlignment: Alignment
  /// It can be dragged, and others dropped on it (hand-made collections, in their own order).
  let canReorder: Bool
  let remove: () -> Void
  /// A slot dragged here, by its ID: it takes this one's place.
  let moveHere: (UUID) -> Void

  @State private var isHovered = false
  @State private var isTargeted = false
  /// How far a swipe has pulled it left (iPhone).
  @State private var swipe: CGFloat = 0

  func body(content: Content) -> some View {
    reorderable(
      swipeable(content)
        .overlay(alignment: removeAlignment) { removeButton }
        .onHover { isHovered = $0 }
        .contextMenu {
          Button("Remove from collection", systemImage: "minus.circle", action: remove)
        }
    )
  }

  /// Mac: a small × on hover, held for 0.7 s while a gold ring fills (`RemovalRule`). On
  /// touch, the swipe and the long-press menu do this instead.
  @ViewBuilder private var removeButton: some View {
    #if os(macOS)
      if isHovered {
        HoldToRemove(help: "Hold to remove from collection", action: remove) { progress in
          Image(systemName: "xmark").font(Theme.icon(10, .bold))
            .foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background(Theme.scrim, in: Circle())
            .overlay { HoldRing(progress: progress) }
            .padding(Theme.slotInset)
        }
      }
    #endif
  }

  /// iPhone: pulled left past a third of its width (or 90 pt), it goes; less springs back.
  @ViewBuilder private func swipeable(_ content: Content) -> some View {
    #if os(iOS)
      content
        .offset(x: swipe)
        .background(alignment: .trailing) {
          Image(systemName: "minus.circle.fill").font(Theme.icon(20))
            .foregroundStyle(Theme.muted)
            .padding(.trailing, 12)
            .opacity(swipe < -24 ? 1 : 0)
        }
        .simultaneousGesture(
          DragGesture(minimumDistance: 20)
            .onChanged { drag in
              let size = drag.translation
              guard abs(size.width) > abs(size.height) * 1.5 else { return }
              swipe = min(0, size.width)
            }
            .onEnded { drag in
              if drag.translation.width < -90 {
                remove()
              }
              withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { swipe = 0 }
            }
        )
    #else
      content
    #endif
  }

  @ViewBuilder private func reorderable(_ view: some View) -> some View {
    if canReorder {
      view
        .draggable(slotID.uuidString)
        .dropDestination(for: String.self) { dropped, _ in
          guard let id = dropped.first.flatMap(UUID.init(uuidString:)), id != slotID else {
            return false
          }
          moveHere(id)
          return true
        } isTargeted: {
          isTargeted = $0
        }
        .overlay {
          if isTargeted {
            RoundedRectangle(cornerRadius: Theme.size(6)).strokeBorder(Theme.gold, lineWidth: 2)
          }
        }
    } else {
      view
    }
  }
}
